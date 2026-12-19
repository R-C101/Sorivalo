import Cocoa

func runResolutionTests() {
    let points = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    let display = CGRect(x: 0, y: 0, width: 3840, height: 2160)
    let native = RenderResolution.native
    expect(
        native.orbPixels(side: points.height, backing: 2) == 2160
            && native.orbPixels(side: display.height, backing: 1) == 2160,
        "native full-screen 4K uses 2160 pixels for both HiDPI and 1x displays")
    expect(
        native.edgeScale(in: points, backing: 2) * points.width == display.width
            && native.lyricScale(width: 1600, backing: 2) == 2,
        "4K borders and lyrics use the full backing scale")
    expect(
        RenderResolution.allCases.map { $0.orbPixels(side: 2160, backing: 1) } == [576, 960, 1440, 2160],
        "3D quality presets have distinct pixel budgets")
    expect(
        RenderResolution.allCases.allSatisfy { $0.orbPixels(side: 240, backing: 2) == 480 },
        "small 3D views avoid unnecessary supersampling")
    expect(
        native.orbPixels(side: 1200, backing: 1) == 1200 && native.orbPixels(side: 1200, backing: 2) == 2400,
        "moving to Retina changes pixel density")
    let stage = Stage()
    var frame = Frame()
    frame.resolution = .native
    frame.pulse = 1
    frame.bands = Bands(repeating: 1)
    for light: Lighting in [.bars, .strips, .wave, .meter, .stars, .glass] {
        frame.light = light
        let regions = light.paintRegions(in: display)
        let area = regions.reduce(0) { $0 + $1.width * $1.height }
        expect(
            !regions.isEmpty && area < display.width * display.height * 0.4
                && regions.allSatisfy {
                    display.contains($0) && !$0.contains(CGPoint(x: display.midX, y: display.midY))
                },
            "\(light.rawValue) avoids rasterizing the 4K center")
        // Draw at maximum energy and erase only the proposed edge strips.
        // A non-empty image means the optimization would crop a visual.
        let sample = bitmap(1100, 650) { c in
            let bounds = CGRect(x: 0, y: 0, width: 1100, height: 650)
            stage.lighting(c, bounds, frame, overlay: false, controls: false)
            for rect in light.paintRegions(in: bounds) { c.clear(rect) }
        }
        let bytes = sample.dataProvider!.data!
        let blank = Data(count: CFDataGetLength(bytes))
        expect((bytes as Data) == blank, "\(light.rawValue) strips preserve the full effect")
    }
}
