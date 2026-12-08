import SceneKit
import UIKit

/// 内置立体踏板车：车型 GLB 缺失、下载失败或解析失败时的兜底。
/// 几何全部在代码里生成，不依赖任何打包模型文件，因此 3D 回放不会再退回蓝点。
enum ReplayVehiclePlaceholder {
    /// 兜底车模在场景树里的标记名：回放光标据此套用额外的朝向修正。
    static let rootNodeName = "replay-placeholder"

    /// 兜底车模的朝向修正（度）。几何按车头朝 -Z 生成，而回放光标默认给官方模型
    /// 加了 +90° 的 `modelYawBias`，这里抵掉 90° 让兜底车头正对行进方向。
    /// 真机若发现车头横过来，只调这一个数（±90 / 180）。
    static let yawTrim: Double = -90

    /// 只生成车辆几何；外层缩放、阴影、灯光和机位交给 `ReplayMapModel`。
    /// 尺寸按真实踏板车比例（车长约 1.85m），`ReplayMapModel.fit` 会再归一化。
    static func vehicleScene() -> SCNScene {
        let scene = SCNScene()
        let bike = SCNNode()
        bike.name = rootNodeName
        scene.rootNode.addChildNode(bike)

        let body = material(UIColor(red: 0.93, green: 0.94, blue: 0.96, alpha: 1), metallic: 0.22, roughness: 0.42)
        let shell = material(UIColor(red: 0.20, green: 0.22, blue: 0.27, alpha: 1), metallic: 0.55, roughness: 0.45)
        let seat = material(UIColor(red: 0.11, green: 0.12, blue: 0.15, alpha: 1), metallic: 0.02, roughness: 0.92)
        let tyre = material(UIColor(red: 0.08, green: 0.08, blue: 0.09, alpha: 1), metallic: 0.0, roughness: 0.95)
        let rim = material(UIColor(red: 0.62, green: 0.66, blue: 0.72, alpha: 1), metallic: 0.9, roughness: 0.28)
        let headlamp = material(UIColor(red: 1.0, green: 0.94, blue: 0.76, alpha: 1),
                                metallic: 0.0, roughness: 0.18,
                                emission: UIColor(red: 1.0, green: 0.93, blue: 0.72, alpha: 1))
        let taillamp = material(UIColor(red: 0.85, green: 0.12, blue: 0.12, alpha: 1),
                                metallic: 0.0, roughness: 0.3,
                                emission: UIColor(red: 0.9, green: 0.1, blue: 0.1, alpha: 1))

        // 车轮：轮轴沿 X，前后各一（车头朝 -Z）
        bike.addChildNode(wheel(radius: 0.255, width: 0.085, tyre: tyre, rim: rim, at: SCNVector3(0, 0.255, 0.60)))
        bike.addChildNode(wheel(radius: 0.255, width: 0.085, tyre: tyre, rim: rim, at: SCNVector3(0, 0.255, -0.60)))

        // 踏板与车身侧板
        bike.addChildNode(box(0.34, 0.07, 0.80, chamfer: 0.03, body, at: SCNVector3(0, 0.33, 0.06)))
        bike.addChildNode(box(0.30, 0.26, 0.72, chamfer: 0.05, shell, at: SCNVector3(0, 0.46, 0.30)))
        bike.addChildNode(box(0.26, 0.18, 0.34, chamfer: 0.04, body, at: SCNVector3(0, 0.50, -0.30)))

        // 座垫与靠背
        bike.addChildNode(box(0.31, 0.09, 0.46, chamfer: 0.04, seat, at: SCNVector3(0, 0.74, 0.34)))
        bike.addChildNode(box(0.10, 0.26, 0.12, chamfer: 0.03, shell, at: SCNVector3(0, 0.60, 0.52)))

        // 前叉与前轮挡泥板
        let fork = box(0.07, 0.52, 0.08, chamfer: 0.02, shell, at: SCNVector3(0, 0.50, -0.60))
        fork.eulerAngles = SCNVector3(-0.18, 0, 0)
        bike.addChildNode(fork)
        bike.addChildNode(box(0.16, 0.05, 0.34, chamfer: 0.02, body, at: SCNVector3(0, 0.46, -0.62)))

        // 车头罩、风挡、大灯
        bike.addChildNode(box(0.25, 0.30, 0.18, chamfer: 0.05, body, at: SCNVector3(0, 0.86, -0.62)))
        let shield = box(0.24, 0.30, 0.02, chamfer: 0.01, rim, at: SCNVector3(0, 1.06, -0.63))
        shield.eulerAngles = SCNVector3(-0.22, 0, 0)
        shield.geometry?.materials = [material(UIColor(red: 0.74, green: 0.82, blue: 0.90, alpha: 0.55),
                                              metallic: 0.1, roughness: 0.08)]
        bike.addChildNode(shield)
        bike.addChildNode(box(0.17, 0.10, 0.05, chamfer: 0.02, headlamp, at: SCNVector3(0, 0.84, -0.72)))

        // 车把
        bike.addChildNode(box(0.62, 0.045, 0.05, chamfer: 0.02, shell, at: SCNVector3(0, 1.00, -0.60)))
        for side in [-1.0, 1.0] {
            bike.addChildNode(box(0.06, 0.06, 0.12, chamfer: 0.02, seat,
                                  at: SCNVector3(Float(0.27 * side), 1.00, -0.55)))
        }

        // 尾灯
        bike.addChildNode(box(0.14, 0.06, 0.04, chamfer: 0.01, taillamp, at: SCNVector3(0, 0.60, 0.68)))

        return scene
    }

    /// 交给回放地图的兜底场景。生成一次后复用：光标每帧都会读它。
    static func mapScene() -> SCNScene {
        if let cache { return cache }
        let scene = ReplayMapModel.prepared(from: vehicleScene(), vin: rootNodeName)
        cache = scene
        return scene
    }

    private static var cache: SCNScene?

    private static func material(
        _ color: UIColor,
        metallic: CGFloat,
        roughness: CGFloat,
        emission: UIColor? = nil
    ) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        material.diffuse.contents = color
        material.metalness.contents = metallic
        material.roughness.contents = roughness
        if let emission { material.emission.contents = emission }
        material.isDoubleSided = true
        return material
    }

    private static func box(
        _ width: CGFloat, _ height: CGFloat, _ length: CGFloat,
        chamfer: CGFloat,
        _ material: SCNMaterial,
        at position: SCNVector3
    ) -> SCNNode {
        let geometry = SCNBox(width: width, height: height, length: length, chamferRadius: chamfer)
        geometry.materials = [material]
        let node = SCNNode(geometry: geometry)
        node.position = position
        return node
    }

    private static func wheel(
        radius: CGFloat,
        width: CGFloat,
        tyre: SCNMaterial,
        rim: SCNMaterial,
        at position: SCNVector3
    ) -> SCNNode {
        let hub = SCNNode()
        hub.position = position
        // 圆柱轴向默认沿 Y；绕 Z 转 90° 让轮轴躺到 X 上，轮子才沿 Z 滚动
        hub.eulerAngles = SCNVector3(0, 0, Float.pi / 2)

        let tyreGeometry = SCNCylinder(radius: radius, height: width)
        tyreGeometry.radialSegmentCount = 28
        tyreGeometry.materials = [tyre]
        hub.addChildNode(SCNNode(geometry: tyreGeometry))

        let rimGeometry = SCNCylinder(radius: radius * 0.55, height: width * 1.06)
        rimGeometry.radialSegmentCount = 24
        rimGeometry.materials = [rim]
        hub.addChildNode(SCNNode(geometry: rimGeometry))
        return hub
    }
}
