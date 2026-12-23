import SwiftUI
import UIKit
import AVKit
import MediaPlayer

/// Native UIKit video host surface.
/// Reuses the controller's stable UIView so SwiftUI updates never recreate or flicker the video layer.
struct PlayerVideoSurfaceView: UIViewRepresentable {
    let hostSurfaceView: UIView

    func makeUIView(context: Context) -> UIView {
        let wrapper = UIView(frame: .zero)
        wrapper.backgroundColor = .black
        wrapper.clipsToBounds = true
        attach(hostSurfaceView, to: wrapper)
        return wrapper
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        if hostSurfaceView.superview !== uiView {
            attach(hostSurfaceView, to: uiView)
        }
    }

    private func attach(_ surface: UIView, to container: UIView) {
        surface.removeFromSuperview()
        surface.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(surface)
        NSLayoutConstraint.activate([
            surface.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            surface.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            surface.topAnchor.constraint(equalTo: container.topAnchor),
            surface.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
    }
}

/// Native AirPlay route picker button styled in Obsidian Cinema Amber Gold.
struct AirPlayRoutePickerButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView(frame: .zero)
        picker.tintColor = .white
        picker.activeTintColor = CinemaTheme.amberUIColor
        picker.prioritizesVideoDevices = true
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

enum PlayerGestureHUDState: Equatable {
    case brightness(Float)
    case volume(Float)
    case seek(target: Double, delta: Double, duration: Double)
}

/// Native UIKit gesture recognizer overlay to avoid SwiftUI gesture conflicts during playback.
/// Supports: single tap (toggle controls), double tap (play/pause), left-side vertical drag (brightness),
/// right-side vertical drag (system volume via MPVolumeView slider), horizontal drag (seek), and lock-screen interception.
struct PlayerGestureOverlay: UIViewRepresentable {
    let isLocked: Bool
    let isLive: Bool
    let currentTime: Double
    let duration: Double
    let onSingleTap: () -> Void
    let onDoubleTap: () -> Void
    let onHUDChanged: (PlayerGestureHUDState?) -> Void
    let onSeekCommit: (Double) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.backgroundColor = .clear

        // Hidden MPVolumeView so vertical right-side pan adjusts real iOS hardware volume cleanly
        let volumeView = MPVolumeView(frame: CGRect(x: -1000, y: -1000, width: 1, height: 1))
        volumeView.alpha = 0.001
        view.addSubview(volumeView)
        context.coordinator.volumeView = volumeView

        let singleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleSingleTap))
        singleTap.numberOfTapsRequired = 1

        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleDoubleTap))
        doubleTap.numberOfTapsRequired = 2
        singleTap.require(toFail: doubleTap)

        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        pan.maximumNumberOfTouches = 1

        view.addGestureRecognizer(singleTap)
        view.addGestureRecognizer(doubleTap)
        view.addGestureRecognizer(pan)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.parent = self
    }

    final class Coordinator: NSObject {
        enum PanAxis {
            case none
            case brightness
            case volume
            case seek
        }

        var parent: PlayerGestureOverlay
        weak var volumeView: MPVolumeView?

        private var activeAxis: PanAxis = .none
        private var initialBrightness: Float = 0.5
        private var initialVolume: Float = 0.5
        private var initialSeekTime: Double = 0
        private var pendingSeekTarget: Double = 0

        init(parent: PlayerGestureOverlay) {
            self.parent = parent
        }

        private var systemVolumeSlider: UISlider? {
            volumeView?.subviews.compactMap { $0 as? UISlider }.first
        }

        @objc func handleSingleTap() {
            parent.onSingleTap()
        }

        @objc func handleDoubleTap() {
            guard !parent.isLocked else {
                parent.onSingleTap()
                return
            }
            parent.onDoubleTap()
        }

        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            guard !parent.isLocked, let view = gesture.view else { return }
            let translation = gesture.translation(in: view)
            let location = gesture.location(in: view)

            switch gesture.state {
            case .began:
                activeAxis = .none
                initialBrightness = Float(UIScreen.main.brightness)
                initialVolume = systemVolumeSlider?.value ?? AVAudioSession.sharedInstance().outputVolume
                initialSeekTime = parent.currentTime
                pendingSeekTarget = parent.currentTime

            case .changed:
                if activeAxis == .none {
                    let absX = abs(translation.x)
                    let absY = abs(translation.y)
                    guard max(absX, absY) > 10 else { return }
                    if absX > absY {
                        guard !parent.isLive && parent.duration > 0 else { return }
                        activeAxis = .seek
                    } else {
                        activeAxis = location.x < (view.bounds.width * 0.5) ? .brightness : .volume
                    }
                }

                switch activeAxis {
                case .brightness:
                    let delta = Float(-translation.y / max(view.bounds.height * 0.75, 160))
                    let next = min(max(initialBrightness + delta, 0.0), 1.0)
                    UIScreen.main.brightness = CGFloat(next)
                    parent.onHUDChanged(.brightness(next))

                case .volume:
                    let delta = Float(-translation.y / max(view.bounds.height * 0.75, 160))
                    let next = min(max(initialVolume + delta, 0.0), 1.0)
                    systemVolumeSlider?.value = next
                    parent.onHUDChanged(.volume(next))

                case .seek:
                    let width = max(Double(view.bounds.width), 240)
                    let span = min(max(parent.duration * 0.45, 60.0), 240.0)
                    let deltaSec = (Double(translation.x) / width) * span
                    let target = min(max(initialSeekTime + deltaSec, 0), parent.duration)
                    pendingSeekTarget = target
                    parent.onHUDChanged(.seek(target: target, delta: target - initialSeekTime, duration: parent.duration))

                case .none:
                    break
                }

            case .ended, .cancelled, .failed:
                if activeAxis == .seek, gesture.state == .ended {
                    parent.onSeekCommit(pendingSeekTarget)
                }
                activeAxis = .none
                parent.onHUDChanged(nil)

            default:
                break
            }
        }
    }
}
