#include <metal_stdlib>
#include <SwiftUI/SwiftUI.h>
using namespace metal;
static float bellHG(float v) { return exp(-v*v); }
static float lumaHG(half4 c) {return dot(float3(c.rgb),float3(.25,.65,.10))*255;}
[[ stitchable ]] half4 fishSurface(float2 xy, SwiftUI::Layer layer, texture2d<half> mask,
    float2 size,float2 dims,float4 basis,float4 params,float4 motion) {
    constexpr sampler nearestSampler(coord::normalized,address::clamp_to_zero,filter::nearest);
    float2 pos=xy*dims/size,src=pos,axis=basis.zw,normal=float2(-axis.y,axis.x);
    float L=params.x,B=params.y,limit=params.z,unit=L/710.0;
    bool directed=params.w>.5,wide=B/L>.458;
    float a=0,b=0;
    for(int j=0;j<4;j++) {
        a=.5+dot(src-basis.xy,axis)/L;
        b=dot(src-basis.xy,normal)/B;
        float u=directed?smoothstep(.095,.905,a):0;
        float z=mix(motion.x,motion.y,u)*(directed?(wide?166.:134.):36.)*limit*(1-.55*u);
        float drift=(wide?-6.:5.)*motion.x*(1-u)+7*sin(3.14*u)*(motion.x-motion.y);
        float2 offset=directed?unit*limit*(normal*drift-axis*10*motion.x*(1-u)):float2(0);
        src=basis.xy+(pos-basis.xy-offset)*(815-z)/815;
    }
    float2 uv=src/dims;
    if(mask.sample(nearestSampler,uv).r<=.706h) {
        if(mask.sample(nearestSampler,pos/dims).r>.706h) {
            for(int j=1;j<=64;j++) {
                for(int side=-1;side<=1;side+=2) {
                    float2 q=(pos+normal*float(side*j))/dims;
                    if(all(q>=0.0)&&all(q<=1.0)&&mask.sample(nearestSampler,q).r<=.706h)
                        return layer.sample(q*size);
                }
            }
        }
        float2 shadow=(pos-float2(-18,28)*unit*motion.x*limit)/dims;
        float dark=float(mask.sample(nearestSampler,shadow).r)*(.69*motion.x+.17*motion.y)*limit;
        return layer.sample(xy)*half4(half3(1-dark),1);
    }
    float2 q=uv*size;
    half4 color=layer.sample(q);
    float3 c=float3(color.rgb)*255;
    if(motion.z<=0 || a<.065 || a>.9 || abs(b)>.43 ||
       (c.r>100 && c.r-c.g>27 && c.g-c.b>10 && c.r-c.b>62) ||
       (c.g>1.34*c.r && c.g>1.25*c.b)) return color;
    int margin=max(3,2*max(1,int(round(3*unit))));
    for(int j=1;j<=margin;j++) {
        float2 du=float2(j,0)/dims,dv=float2(0,j)/dims;
        if(min(min(mask.sample(nearestSampler,uv+du).r,mask.sample(nearestSampler,uv-du).r),
            min(mask.sample(nearestSampler,uv+dv).r,mask.sample(nearestSampler,uv-dv).r))<.706h) return color;
    }
    float2 step=size/dims*max(1.,round(3*unit));
    float l=lumaHG(color);
    float left=lumaHG(layer.sample(q-float2(step.x,0))),right=lumaHG(layer.sample(q+float2(step.x,0)));
    float above=lumaHG(layer.sample(q-float2(0,step.y))),below=lumaHG(layer.sample(q+float2(0,step.y)));
    float nearY=(left+right+above+below)*.25;
    float f=clamp((max(0.,l-lumaHG(layer.sample(q+step)))+1.8*max(0.,l-nearY))/(wide?54.:74.),0.,1.);
    float ridge=min(1.,abs((right-left)*axis.y-(below-above)*axis.x)/70.);
    uint seed=1664525u*(42u+uint(src.y)*uint(dims.x)+uint(src.x))+1013904223u;
    float tex=float(seed)/4294967296.;
    float curve=wide?.77*(a-.32)-2.9*(a-.32)*(a-.32):-.36+.44*(a-.24)+.12*sin(8*a-1.9)-1.64*(a-.32)*(a-.32);
    float phase=b*2.62+curve+.045*sin(91*a+38*b)+.16*(ridge-.5)+.22*(tex-.5);
    float d=floor(abs(round(phase*256)-motion.w*256));
    float body=wide?.88*bellHG((a-.28)/.16)+.35*bellHG((a-.52)/.21):.85*bellHG((a-.29)/.24)+.34*bellHG((a-.58)/.23);
    if(!directed) body=.67*bellHG((a-.5)/.31);
    float power=motion.z*body*smoothstep(0.,.11,.43-abs(b))*(.35+.65*smoothstep(30.,126.,l));
    float value=d<352?(bellHG(d/66)+.14*bellHG(d/149))*power*(.035+f*f*(.27+tex*.88)+.11*ridge*ridge+.024*tex*f):0;
    float3 gold=(wide?float3(232,184,117):float3(232,153,60))*value/255.;
    return half4(half3(1-(1-float3(color.rgb))*(1-clamp(gold,0.,1.))),color.a);
}
