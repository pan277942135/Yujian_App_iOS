# Licensed fish smoke fixture

`yellow_catfish_cc_by_3_0.jpg` is a Wikimedia Commons 960 × 720 thumbnail of
*Pelteobagrus fulvidraco* (yellow catfish). It is used only as a public,
licensed positive smoke input. It is not a 15-class accuracy benchmark.

- Author: Huangdan2060
- License: [Creative Commons Attribution 3.0](https://creativecommons.org/licenses/by/3.0/)
- Source page: <https://commons.wikimedia.org/wiki/File:Yellow_catfish_Pelteobagrus_fulvidraco_1.JPG>
- Downloaded derivative: <https://thumb.wikimedia.org/wikipedia/commons/thumb/a/a6/Yellow_catfish_Pelteobagrus_fulvidraco_1.JPG/960px-Yellow_catfish_Pelteobagrus_fulvidraco_1.JPG>
- SHA-256: `9e8d67756076cd28d7c5ca76594aae75ee311cb6f2ff0965af554d2633afa3ee`
- Image changes: none by this project; the source is the Wikimedia-served 960 px thumbnail.

The Simulator regression script imports this image into the booted Simulator's
Photos library with `simctl addmedia`. The UI test opens the app's system
PhotosPicker and selects the library item before running the ONNX detector,
single-fish gate, TFLite classifier, independent Result page, local save,
restart readback, and same-attempt Evidence ZIP export/open flow. The UI test
does not receive photo bytes through launch arguments or environment variables.
The app target does not bundle this fixture.
