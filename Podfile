source 'https://cdn.cocoapods.org/'

platform :ios, '17.0'
install! 'cocoapods', :deterministic_uuids => true

target 'YujianApp' do
  use_frameworks! :linkage => :static

  temp_dir = ENV.fetch('TMPDIR', '/tmp').sub(%r{/+$}, '')
  ort_pods_dir = ENV['YUJIAN_ORT_PODS_DIR'] || File.join(temp_dir, 'yujian-onnxruntime-pods-1.29.0')
  if ort_pods_dir && File.directory?(File.join(ort_pods_dir, 'onnxruntime-objc'))
    pod 'onnxruntime-c', :path => File.join(ort_pods_dir, 'onnxruntime-c')
    pod 'onnxruntime-objc', :path => File.join(ort_pods_dir, 'onnxruntime-objc')
  else
    pod 'onnxruntime-objc', '1.29.0'
  end

  pod 'TensorFlowLiteSwift/Core', '2.17.0'
  pod 'TensorFlowLiteSwift/Privacy', '2.17.0'

  target 'YujianAppTests' do
    inherit! :search_paths
  end
end
