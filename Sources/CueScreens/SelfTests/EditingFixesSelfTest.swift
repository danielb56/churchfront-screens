// Development self-tests: compiled into debug builds only, never into a release.
#if DEBUG
import Foundation
import CoreGraphics

/// Checks for LowerThird.lines, MediaAdjust.sizeRange, adjust_media custom sizing,
/// and set_screen/get_show Scripture Wave layout controls. Part of `BugfixSelfTest`.
extension BugfixSelfTest {
    static func editingFixes(_ check: (String, Bool) -> Void) {
        // MARK: LowerThird.lines with trailing blank lines and carriage returns

        var lt = LowerThird(name: "Lines check")
        lt.split = .lastLine
        check("editfix.lt.lastLine.spaces", lt.lines("Verse\nJohn 3:16\n  ") == ("Verse", "John 3:16"))
        check("editfix.lt.lastLine.crlf", lt.lines("Line one\r\nLine two\r\nJohn 3:16\r\n \t \r\n") == ("Line one Line two", "John 3:16"))
        check("editfix.lt.lastLine.single", lt.lines("Alone\n   \r\n") == ("Alone", ""))

        lt.split = .firstLine
        check("editfix.lt.firstLine.trailing", lt.lines("Heading\nBody 1\nBody 2\n  \r\n") == ("Heading", "Body 1\nBody 2"))
        check("editfix.lt.firstLine.single", lt.lines("Alone\n   \r\n") == ("Alone", ""))

        lt.split = .none
        check("editfix.lt.none.trailing", lt.lines("First\nSecond\n  \r\n") == ("First\nSecond", ""))
        check("editfix.lt.none.single", lt.lines("Alone\n   \r\n") == ("Alone", ""))
        check("editfix.lt.allBlank", lt.lines("  \r\n\t\n") == ("", ""))

        // MARK: MediaAdjust.sizeRange

        let canvasRange = MediaAdjust.sizeRange(for: canvasSize)
        check("editfix.sizeRange.canvas", canvasRange.width == 20...3840 && canvasRange.height == 20...2160)
        let boxRange = MediaAdjust.sizeRange(for: CGSize(width: 400, height: 300))
        check("editfix.sizeRange.box", boxRange.width == 20...800 && boxRange.height == 20...600)
        let tinyRange = MediaAdjust.sizeRange(for: CGSize(width: 5, height: 8))
        check("editfix.sizeRange.tiny", tinyRange.width == 20...20 && tinyRange.height == 20...20)
        let zeroRange = MediaAdjust.sizeRange(for: CGSize(width: 0, height: -4))
        check("editfix.sizeRange.zeroNegative", zeroRange.width == 20...20 && zeroRange.height == 20...20)
        let nanRange = MediaAdjust.sizeRange(for: CGSize(width: CGFloat.nan, height: CGFloat.infinity))
        check("editfix.sizeRange.nonFinite", nanRange.width == 20...20 && nanRange.height == 20...20)

        // clampedSize clamps width and height apart; fittedSize scales down keeping shape.
        check("editfix.clampedSize.apart",
              MediaAdjust.clampedSize(CGSize(width: 5000, height: 5), for: canvasSize) == CGSize(width: 3840, height: 20))
        let tallFitted = MediaAdjust.fittedSize(CGSize(width: 1920, height: 3413), for: canvasSize)
        check("editfix.fittedSize.tallKeepsShape",
              canvasRange.width.contains(tallFitted.width) && canvasRange.height.contains(tallFitted.height)
              && abs((tallFitted.width / tallFitted.height) - (1920.0 / 3413.0)) < 0.002)
        let inRange = CGSize(width: 1200, height: 800)
        check("editfix.fittedSize.inRangeUnchanged", MediaAdjust.fittedSize(inRange, for: canvasSize) == inRange)
        let extreme = MediaAdjust.fittedSize(CGSize(width: 10, height: 5000), for: canvasSize)
        check("editfix.fittedSize.extremeValid",
              extreme.width == 20 && canvasRange.height.contains(extreme.height))

        // MARK: adjust_media custom sizing and validation

        let store = Store.shared
        let mediaBefore = store.show.media
        let screensBefore = store.show.screens
        let binName = "cs-editfix-\(UUID().uuidString).png"
        let binItem = MediaRef(path: "/tmp/\(binName)", kind: .image)
        var placedMedia = MediaRef(path: "/tmp/cs-editfix-placed-\(UUID().uuidString).png", kind: .image)
        placedMedia.id = UUID()
        var placedEl = PlacedMedia.element(for: placedMedia)
        placedEl.box = Box(x: 100, y: 100, w: 400, h: 300)
        var slide = Slide.text("")
        slide.elements = [placedEl]
        let pres = Presentation(name: "EditFix Adjust Pres", kind: .other,
                                groups: [SlideGroup(name: "Slide", color: .white, slides: [slide])])
        store.editShow { $0.media.append(binItem) }
        store.update(pres)
        defer {
            store.delete(pres.id)
            store.editShow {
                $0.media = mediaBefore
                $0.screens = screensBefore
            }
            OutputWindows.shared.sync()
        }

        func currentBin() -> MediaRef? { store.show.media.first { $0.name == binName } }
        func throwsAdjust(_ input: [String: Any]) -> Bool {
            do { _ = try TransitionTools.adjust(input); return false }
            catch { return true }
        }

        // Validation rejections while scaling is default (fill).
        check("editfix.adjust.rejectCustomNoSizes",
              throwsAdjust(["media": binName, "scaling": "custom"]) && currentBin()?.adjust == nil)
        check("editfix.adjust.rejectCustomOneSize",
              throwsAdjust(["media": binName, "scaling": "custom", "width": 400]) && currentBin()?.adjust == nil)
        check("editfix.adjust.rejectImplicitCustomOneSize",
              throwsAdjust(["media": binName, "width": 400]) && currentBin()?.adjust == nil)
        check("editfix.adjust.rejectFitWithWidth",
              throwsAdjust(["media": binName, "scaling": "fit", "width": 400]) && currentBin()?.adjust == nil)
        check("editfix.adjust.rejectFillWithHeight",
              throwsAdjust(["media": binName, "scaling": "fill", "height": 200]) && currentBin()?.adjust == nil)
        check("editfix.adjust.rejectStretchWithSizes",
              throwsAdjust(["media": binName, "scaling": "stretch", "width": 400, "height": 200]) && currentBin()?.adjust == nil)
        check("editfix.adjust.rejectNaNMissingWidth",
              throwsAdjust(["media": binName, "scaling": "custom", "width": Double.nan, "height": 200]) && currentBin()?.adjust == nil)

        // Non-finite width is ignored when switching to fit.
        let fitOut = try? TransitionTools.adjust(["media": binName, "scaling": "fit", "width": Double.infinity])
        check("editfix.adjust.ignoreNonFiniteOnFit", fitOut != nil && currentBin()?.adjust?.scaling == .fit)

        // Giving both width and height without scaling switches to custom.
        _ = try? TransitionTools.adjust(["media": binName, "width": 400, "height": 225])
        if let m = currentBin(), let a = m.adjust {
            check("editfix.adjust.bothSizesSwitchesCustom", a.scaling == .custom && a.width == 400 && a.height == 225)
            check("editfix.adjust.describeCustom", TransitionTools.describe(m).contains("custom 400 by 225"))
        } else {
            check("editfix.adjust.bothSizesSwitchesCustom", false)
            check("editfix.adjust.describeCustom", false)
        }

        // One size alone when already custom updates only that dimension.
        _ = try? TransitionTools.adjust(["media": binName, "width": 500])
        check("editfix.adjust.oneSizeWidth", currentBin()?.adjust?.scaling == .custom && currentBin()?.adjust?.width == 500 && currentBin()?.adjust?.height == 225)
        _ = try? TransitionTools.adjust(["media": binName, "scaling": "custom", "height": 300, "zoom": Double.nan])
        check("editfix.adjust.oneSizeHeight", currentBin()?.adjust?.scaling == .custom && currentBin()?.adjust?.width == 500 && currentBin()?.adjust?.height == 300 && currentBin()?.adjust?.zoom == 1)

        // Rejecting non-custom scaling with a size leaves existing custom media unchanged.
        check("editfix.adjust.rejectFitWithSizeLeavesCustom",
              throwsAdjust(["media": binName, "scaling": "fit", "width": 600])
              && currentBin()?.adjust?.scaling == .custom && currentBin()?.adjust?.width == 500 && currentBin()?.adjust?.height == 300)

        // Clamping to canvas size (1920x1080 -> 20...3840, 20...2160).
        _ = try? TransitionTools.adjust(["media": binName, "width": 5000, "height": 5])
        check("editfix.adjust.clampCanvas", currentBin()?.adjust?.width == 3840 && currentBin()?.adjust?.height == 20)

        // Placed element clamps to its own box (400x300 -> 20...800, 20...600).
        _ = try? TransitionTools.adjust(["presentation": pres.id.uuidString, "slide": 1, "placed": 1, "width": 1000, "height": 5])
        let placedAfter = store.presentation(pres.id)?.groups.first?.slides.first?.elements.first?.media
        check("editfix.adjust.clampPlacedBox",
              placedAfter?.adjust?.scaling == .custom && placedAfter?.adjust?.width == 800 && placedAfter?.adjust?.height == 20
              && placedAfter.map { TransitionTools.describe($0).contains("custom 800 by 20") } == true)

        // MARK: set_screen and get_show Scripture Wave controls

        let waveName = "EditFix Wave Screen"
        func waveScreen() -> ScreenConfig? { store.show.screens.first { $0.name == waveName } }
        func getShowWave() -> [String: Any]? {
            ((try? AssistantTools.showView(["section": "screens"]))?["screens"] as? [[String: Any]])?.first { $0["name"] as? String == waveName }
        }

        let created = AssistantTools.setScreen(["name": waveName, "content": "scripture_wave", "output": "none", "background_solid": 0.1])
        check("editfix.wave.backgroundSolidClamped", !created.isError && waveScreen()?.plateOpacity == 0.25 && getShowWave()?["background_solid"] as? Double == 0.25)
        check("editfix.wave.defaultGetShow", getShowWave()?["wave_layout"] as? String == "lower_third" && getShowWave()?["wave_lines"] as? Int == 0)

        let badLayout = AssistantTools.setScreen(["name": waveName, "wave_layout": "top"])
        check("editfix.wave.rejectUnknownLayout",
              badLayout.isError && badLayout.text.contains("lower_third") && badLayout.text.contains("left_panel")
              && waveScreen()?.waveLeft == nil)

        let badLowHigh = AssistantTools.setScreen(["name": waveName, "wave_lines": 7])
        let badLowLow = AssistantTools.setScreen(["name": waveName, "wave_lines": 1])
        let badFrac = AssistantTools.setScreen(["name": waveName, "wave_lines": 3.5])
        let badHuge = AssistantTools.setScreen(["name": waveName, "wave_lines": 9.3e18])
        let badPow63 = AssistantTools.setScreen(["name": waveName, "wave_lines": 9223372036854775808.0])
        check("editfix.wave.rejectLowerThirdOutOfRange",
              badLowHigh.isError && badLowHigh.text.contains("2") && badLowHigh.text.contains("6")
              && badLowLow.isError && badFrac.isError && waveScreen()?.waveLines == nil)
        check("editfix.wave.rejectHugeOverflow",
              badHuge.isError && badPow63.isError && waveScreen()?.waveLines == nil)

        let okLow = AssistantTools.setScreen(["name": waveName, "wave_lines": 4])
        check("editfix.wave.setLowerThirdLines", !okLow.isError && waveScreen()?.waveLines == 4 && getShowWave()?["wave_lines"] as? Int == 4)

        // Switching to left_panel with a lower-third line count must reject and leave waveLeft unchanged.
        let badSwitch = AssistantTools.setScreen(["name": waveName, "wave_layout": "left_panel", "wave_lines": 4])
        check("editfix.wave.rejectSwitchWithBadLines",
              badSwitch.isError && badSwitch.text.contains("6") && badSwitch.text.contains("10")
              && waveScreen()?.waveLeft == nil && waveScreen()?.waveSideLines == nil)

        let okLeft = AssistantTools.setScreen(["name": waveName, "wave_layout": "left_panel", "wave_lines": 8])
        check("editfix.wave.setLeftPanel",
              !okLeft.isError && waveScreen()?.waveLeft == true && waveScreen()?.waveSideLines == 8
              && getShowWave()?["wave_layout"] as? String == "left_panel" && getShowWave()?["wave_lines"] as? Int == 8)

        let badLeftHigh = AssistantTools.setScreen(["name": waveName, "wave_lines": 11])
        check("editfix.wave.rejectLeftOutOfRange", badLeftHigh.isError && waveScreen()?.waveSideLines == 8)

        let resetLeft = AssistantTools.setScreen(["name": waveName, "wave_lines": 0])
        check("editfix.wave.resetLeftAuto", !resetLeft.isError && waveScreen()?.waveSideLines == nil && getShowWave()?["wave_lines"] as? Int == 0)

        let backLower = AssistantTools.setScreen(["name": waveName, "wave_layout": "lower_third"])
        check("editfix.wave.backToLowerThird",
              !backLower.isError && waveScreen()?.waveLeft == nil
              && getShowWave()?["wave_layout"] as? String == "lower_third" && getShowWave()?["wave_lines"] as? Int == 4)

        let resetLow = AssistantTools.setScreen(["name": waveName, "wave_lines": 0])
        check("editfix.wave.resetLowerAuto", !resetLow.isError && waveScreen()?.waveLines == nil && getShowWave()?["wave_lines"] as? Int == 0)
    }
}
#endif
