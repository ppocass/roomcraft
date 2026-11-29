import Foundation

extension FurnitureTemplates {
    static func buildCabinet(
        name: String,
        width: Double,
        height: Double,
        depth: Double,
        thickness: Double,
        shelves: Int,
        doors: Int,
        body: PartMaterial,
        facade: PartMaterial,
        handle: PartMaterial
    ) throws -> FurnitureRecipe {
        let backThickness = 0.8
        let bodyDepth = doors > 0 ? depth - thickness : depth
        let innerWidth = width - 2 * thickness
        let innerHeight = height - 2 * thickness

        guard width > 0, height > 0, depth > 0, thickness > 0,
              shelves >= 0, doors >= 0,
              innerWidth > 0, innerHeight > 0,
              bodyDepth > backThickness else {
            throw FurnitureError.badDimension(partId: "cabinet")
        }

        var parts: [FurniturePart] = [
            FurniturePart(
                id: "left-side",
                name: "Côté gauche",
                role: "body",
                shape: .box(width: thickness, height: height, depth: bodyDepth),
                position: Vec3(x: 0, y: 0, z: 0),
                material: body
            ),
            FurniturePart(
                id: "right-side",
                name: "Côté droit",
                role: "body",
                shape: .box(width: thickness, height: height, depth: bodyDepth),
                position: Vec3(x: width - thickness, y: 0, z: 0),
                material: body
            ),
            FurniturePart(
                id: "bottom",
                name: "Fond bas",
                role: "body",
                shape: .box(width: innerWidth, height: thickness, depth: bodyDepth),
                position: Vec3(x: thickness, y: 0, z: 0),
                material: body
            ),
            FurniturePart(
                id: "top",
                name: "Dessus",
                role: "body",
                shape: .box(width: innerWidth, height: thickness, depth: bodyDepth),
                position: Vec3(x: thickness, y: height - thickness, z: 0),
                material: body
            ),
            FurniturePart(
                id: "back",
                name: "Fond",
                role: "back",
                shape: .box(width: innerWidth, height: innerHeight, depth: backThickness),
                position: Vec3(x: thickness, y: thickness, z: 0),
                material: body
            )
        ]

        if shelves > 0 {
            let shelfDepth = bodyDepth - backThickness
            for i in 1...shelves {
                let y = thickness + innerHeight * Double(i) / Double(shelves + 1) - thickness * 0.5
                parts.append(FurniturePart(
                    id: "shelf-\(i)",
                    name: "Étagère \(i)",
                    role: "shelf",
                    shape: .box(width: innerWidth, height: thickness, depth: shelfDepth),
                    position: Vec3(x: thickness, y: y, z: backThickness),
                    material: body
                ))
            }
        }

        if doors > 0 {
            let doorWidth = width / Double(doors)
            let handleW = min(1.0, doorWidth)
            let handleH = min(12.0, height)
            let handleD = 2.0
            let handleY = max(0.0, (height - handleH) * 0.5)

            for i in 0..<doors {
                let idx = i + 1
                let doorX = Double(i) * doorWidth
                parts.append(FurniturePart(
                    id: "door-\(idx)",
                    name: "Porte \(idx)",
                    role: "door",
                    shape: .box(width: doorWidth, height: height, depth: thickness),
                    position: Vec3(x: doorX, y: 0, z: depth - thickness),
                    material: facade
                ))

                let rawHandleX: Double
                if doors == 2 {
                    rawHandleX = (i == 0) ? (doorX + doorWidth - 4.0) : (doorX + 3.0)
                } else {
                    rawHandleX = doorX + (doorWidth - handleW) * 0.5
                }
                let handleX = min(max(rawHandleX, doorX), doorX + doorWidth - handleW)

                parts.append(FurniturePart(
                    id: "handle-\(idx)",
                    name: "Poignée \(idx)",
                    role: "handle",
                    shape: .box(width: handleW, height: handleH, depth: handleD),
                    position: Vec3(x: handleX, y: handleY, z: depth),
                    material: handle
                ))
            }
        }

        let recipe = FurnitureRecipe(name: name, parts: parts)
        try recipe.validateParts(checkColors: true)
        return recipe
    }

    static func buildTable(
        name: String,
        width: Double,
        height: Double,
        depth: Double,
        topThickness: Double,
        legSize: Double,
        legInset: Double,
        top: PartMaterial,
        legs: PartMaterial
    ) throws -> FurnitureRecipe {
        let legHeight = height - topThickness
        guard width > 0, height > 0, depth > 0,
              topThickness > 0, legSize > 0, legInset >= 0,
              legHeight > 0,
              2 * (legInset + legSize) <= width,
              2 * (legInset + legSize) <= depth else {
            throw FurnitureError.badDimension(partId: "table")
        }

        let legShape = PartShape.box(width: legSize, height: legHeight, depth: legSize)
        let parts: [FurniturePart] = [
            FurniturePart(
                id: "top",
                name: "Plateau",
                role: "top",
                shape: .box(width: width, height: topThickness, depth: depth),
                position: Vec3(x: 0, y: legHeight, z: 0),
                material: top
            ),
            FurniturePart(
                id: "leg-1",
                name: "Pied arrière gauche",
                role: "leg",
                shape: legShape,
                position: Vec3(x: legInset, y: 0, z: legInset),
                material: legs
            ),
            FurniturePart(
                id: "leg-2",
                name: "Pied arrière droit",
                role: "leg",
                shape: legShape,
                position: Vec3(x: width - legInset - legSize, y: 0, z: legInset),
                material: legs
            ),
            FurniturePart(
                id: "leg-3",
                name: "Pied avant gauche",
                role: "leg",
                shape: legShape,
                position: Vec3(x: legInset, y: 0, z: depth - legInset - legSize),
                material: legs
            ),
            FurniturePart(
                id: "leg-4",
                name: "Pied avant droit",
                role: "leg",
                shape: legShape,
                position: Vec3(x: width - legInset - legSize, y: 0, z: depth - legInset - legSize),
                material: legs
            )
        ]

        let recipe = FurnitureRecipe(name: name, parts: parts)
        try recipe.validateParts(checkColors: true)
        return recipe
    }
}
