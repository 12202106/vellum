import Foundation

public struct DirtyRect: Codable, Equatable, Sendable {
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int

    public init(x: Int, y: Int, width: Int, height: Int) {
        self.x = max(0, x)
        self.y = max(0, y)
        self.width = max(0, width)
        self.height = max(0, height)
    }
}

public enum UndoRecord: Sendable {
    case layerPixels(layerId: UUID, before: Data, after: Data, dirtyRect: DirtyRect)
    case layerMaskPixels(layerId: UUID, before: Data, after: Data, dirtyRect: DirtyRect)
    case layerStructure(
        beforeLayers: [LayerMetadata],
        afterLayers: [LayerMetadata],
        beforeSnapshots: [UUID: Data],
        afterSnapshots: [UUID: Data],
        activeLayerIdBefore: UUID?,
        activeLayerIdAfter: UUID?
    )
    case backgroundColor(before: RGBAColor, after: RGBAColor, beforeVisible: Bool, afterVisible: Bool)

    public var estimatedByteSize: Int {
        switch self {
        case let .layerPixels(_, before, after, _),
             let .layerMaskPixels(_, before, after, _):
            return before.count + after.count + 128
        case let .layerStructure(_, _, beforeSnaps, afterSnaps, _, _):
            let b = beforeSnaps.values.reduce(0) { $0 + $1.count }
            let a = afterSnaps.values.reduce(0) { $0 + $1.count }
            return b + a + 512
        case .backgroundColor:
            return 64
        }
    }
}

/// Bounded undo/redo history enforcing both maximum step count and maximum byte budget.
public final class UndoStack {
    public let maxSteps: Int
    public let maxBytes: Int

    private var undoItems: [UndoRecord] = []
    private var redoItems: [UndoRecord] = []
    private var totalBytes: Int = 0

    public init(maxSteps: Int = 50, maxBytes: Int = 128 * 1024 * 1024) {
        self.maxSteps = max(1, maxSteps)
        self.maxBytes = max(1024, maxBytes)
    }

    public var canUndo: Bool { !undoItems.isEmpty }
    public var canRedo: Bool { !redoItems.isEmpty }
    public var undoCount: Int { undoItems.count }
    public var redoCount: Int { redoItems.count }
    public var currentByteUsage: Int { totalBytes }

    public func push(_ record: UndoRecord) {
        // Clear redo branch on new action
        if !redoItems.isEmpty {
            let redoBytes = redoItems.reduce(0) { $0 + $1.estimatedByteSize }
            totalBytes = max(0, totalBytes - redoBytes)
            redoItems.removeAll()
        }

        undoItems.append(record)
        totalBytes += record.estimatedByteSize
        evictIfNeeded()
    }

    public func undo() -> UndoRecord? {
        guard let item = undoItems.popLast() else { return nil }
        redoItems.append(item)
        return item
    }

    public func redo() -> UndoRecord? {
        guard let item = redoItems.popLast() else { return nil }
        undoItems.append(item)
        return item
    }

    public func clear() {
        undoItems.removeAll()
        redoItems.removeAll()
        totalBytes = 0
    }

    private func evictIfNeeded() {
        while undoItems.count > maxSteps || (totalBytes > maxBytes && undoItems.count > 1) {
            let removed = undoItems.removeFirst()
            totalBytes = max(0, totalBytes - removed.estimatedByteSize)
        }
    }
}
