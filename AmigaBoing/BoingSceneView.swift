import SwiftUI
import SceneKit

struct BoingSceneView: UIViewRepresentable {
    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.scene = context.coordinator.scene
        view.delegate = context.coordinator
        view.antialiasingMode = .multisampling4X
        view.preferredFramesPerSecond = 60
        view.rendersContinuously = true
        view.isPlaying = true
        view.backgroundColor = .black
        return view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {}

    func makeCoordinator() -> BoingCoordinator { BoingCoordinator() }
}

/// Owns the SceneKit scene and runs the bounce physics each frame.
final class BoingCoordinator: NSObject, SCNSceneRendererDelegate {
    let scene = SCNScene()

    private let audio = BoingAudio()
    private let tiltNode = SCNNode()
    private let ballNode = SCNNode()
    private let shadowNode = SCNNode()

    // World: orthographic camera, half-height 5 => visible area 17.78 x 10.
    private let halfHeight: Float = 5
    private let halfWidth: Float = 5 * 16 / 9
    private let radius: Float = 1.9

    // Bounce state. Vertical bounce always returns to the same apex, like the
    // original demo's fixed sinusoidal path.
    private var x: Float = 0
    private var y: Float = 2.5
    private var vx: Float = 3.4
    private var vy: Float = 0
    private let gravity: Float = 9.0
    private var bounceSpeed: Float = 0
    private var spinDirection: Float = -1
    private let spinRate: Float = 1.9
    private var lastTime: TimeInterval?

    override init() {
        super.init()

        scene.background.contents = TestPattern.smpteColorBars()

        let camera = SCNCamera()
        camera.usesOrthographicProjection = true
        camera.orthographicScale = Double(halfHeight)
        camera.zNear = 1
        camera.zFar = 100
        let cameraNode = SCNNode()
        cameraNode.camera = camera
        cameraNode.position = SCNVector3(0, 0, 20)
        scene.rootNode.addChildNode(cameraNode)

        // Ball: flat-shaded checkered sphere on a tilted spin axis.
        let sphere = SCNSphere(radius: CGFloat(radius))
        sphere.segmentCount = 96
        let material = SCNMaterial()
        material.diffuse.contents = BallTexture.checker()
        material.lightingModel = .constant
        material.diffuse.mipFilter = .linear
        sphere.materials = [material]
        ballNode.geometry = sphere

        tiltNode.eulerAngles.z = -0.29 // ~17 degree tilt, like the original
        tiltNode.addChildNode(ballNode)
        scene.rootNode.addChildNode(tiltNode)

        // Soft shadow offset down-right, floating behind the ball.
        let shadowPlane = SCNPlane(width: CGFloat(radius) * 2.3, height: CGFloat(radius) * 2.3)
        let shadowMaterial = SCNMaterial()
        shadowMaterial.diffuse.contents = BallTexture.shadow()
        shadowMaterial.lightingModel = .constant
        shadowMaterial.isDoubleSided = true
        shadowMaterial.writesToDepthBuffer = false
        shadowPlane.materials = [shadowMaterial]
        shadowNode.geometry = shadowPlane
        shadowNode.position = SCNVector3(0, 0, -2)
        shadowNode.opacity = 0.8
        scene.rootNode.addChildNode(shadowNode)

        // Fixed apex: floor is at -halfHeight + radius, apex at +3.0.
        let floorY = -halfHeight + radius + 0.1
        let apex: Float = 3.0
        bounceSpeed = (2 * gravity * (apex - floorY)).squareRoot()
        vy = 0
    }

    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        guard let last = lastTime else {
            lastTime = time
            return
        }
        let dt = min(Float(time - last), 1.0 / 20.0)
        lastTime = time

        x += vx * dt
        vy -= gravity * dt
        y += vy * dt

        let maxX = halfWidth - radius - 0.15
        let floorY = -halfHeight + radius + 0.1

        if x > maxX {
            x = maxX
            vx = -abs(vx)
            spinDirection = -spinDirection
            audio.playBoing(pan: x / halfWidth)
        } else if x < -maxX {
            x = -maxX
            vx = abs(vx)
            spinDirection = -spinDirection
            audio.playBoing(pan: x / halfWidth)
        }

        if y < floorY && vy < 0 {
            y = floorY
            vy = bounceSpeed
            audio.playBoing(pan: x / halfWidth)
        }

        tiltNode.position = SCNVector3(x, y, 0)
        ballNode.eulerAngles.y += spinRate * spinDirection * dt
        shadowNode.position = SCNVector3(x + 0.85, y - 0.5, -2)
    }
}
