import Foundation
import UIKit
import SwiftSignalKit
import TelegramCore
import Photos
import Display
import UniformTypeIdentifiers
import DeviceAccess
import AccountContext
import LegacyComponents

public enum FetchMediaDataState {
    case progress(Float)
    case data(EngineMediaResource.ResourceData)
}

public func fetchMediaData(context: AccountContext, userLocation: MediaResourceUserLocation, customUserContentType: MediaResourceUserContentType? = nil, mediaReference: AnyMediaReference, forceVideo: Bool = false, completeOnError: Bool = false) -> Signal<(FetchMediaDataState, Bool), NoError> {
    var resource: TelegramMediaResource?
    var isImage = true
    var fileExtension: String?
    var userContentType: MediaResourceUserContentType = .other
    if let image = mediaReference.media as? TelegramMediaImage {
        userContentType = .image
        if let video = image.videoRepresentations.last, forceVideo {
            resource = video.resource
            isImage = false
        } else if let representation = largestImageRepresentation(image.representations) {
            resource = representation.resource
        }
    } else if let file = mediaReference.media as? TelegramMediaFile {
        userContentType = MediaResourceUserContentType(file: file)
        resource = file.resource
        if file.isVideo || file.mimeType.hasPrefix("video/") {
            isImage = false
        }
        let maybeExtension = ((file.fileName ?? "") as NSString).pathExtension
        if !maybeExtension.isEmpty {
            fileExtension = maybeExtension
        }
    } else if let webpage = mediaReference.media as? TelegramMediaWebpage, case let .Loaded(content) = webpage.content {
        if let file = content.file {
            resource = file.resource
            if file.isVideo {
                isImage = false
            }
        } else if let image = content.image {
            if let representation = largestImageRepresentation(image.representations) {
                resource = representation.resource
            }
        }
    }
    if let customUserContentType {
        userContentType = customUserContentType
    }

    if let resource = resource {
        let engineResource = EngineMediaResource(resource)
        let fetchedData: Signal<FetchMediaDataState, NoError> = Signal { subscriber in
            let fetched = context.engine.resources.fetch(
                reference: mediaReference.resourceReference(resource),
                userLocation: userLocation,
                userContentType: userContentType
            ).start(error: { _ in
                if completeOnError { subscriber.putCompletion() }
            })
            let status = context.engine.resources.status(resource: engineResource).start(next: { status in
                switch status {
                    case .Local:
                        subscriber.putNext(.progress(1.0))
                    case .Remote:
                        subscriber.putNext(.progress(0.0))
                    case let .Fetching(_, progress):
                        subscriber.putNext(.progress(progress))
                    case let .Paused(progress):
                        subscriber.putNext(.progress(progress))
                }
            })
            let data = context.engine.resources.data(
                resource: engineResource,
                pathExtension: fileExtension,
                waitUntilFetchStatus: true
            ).start(next: { next in
                subscriber.putNext(.data(next))
            }, completed: {
                subscriber.putCompletion()
            })
            return ActionDisposable {
                fetched.dispose()
                status.dispose()
                data.dispose()
            }
        }
        return fetchedData
        |> map { data in
            return (data, isImage)
        }
    } else {
        return .complete()
    }
}

public func saveToCameraRoll(context: AccountContext, userLocation: MediaResourceUserLocation, customUserContentType: MediaResourceUserContentType? = nil, mediaReference: AnyMediaReference, video: AnyMediaReference? = nil) -> Signal<Float, NoError> {
    return saveToCameraRoll(context: context, userLocation: userLocation, customUserContentType: customUserContentType, mediaReference: mediaReference, video: video, validate: { .single(true) })
    |> mapToSignal { update -> Signal<Float, NoError> in
        switch update {
        case let .progress(value): return .single(value)
        case let .finished(success): return success ? .single(1.0) : .complete()
        }
    }
}

enum CameraRollUpdate {
    case progress(Float)
    case finished(Bool)
}

// Progress can reach 1.0 before Photos authorizes or commits the write.
func saveToCameraRoll(context: AccountContext, userLocation: MediaResourceUserLocation, customUserContentType: MediaResourceUserContentType?, mediaReference: AnyMediaReference, video: AnyMediaReference?, validate: @escaping () -> Signal<Bool, NoError>) -> Signal<CameraRollUpdate, NoError> {
    let mediaData = fetchMediaData(context: context, userLocation: userLocation, customUserContentType: customUserContentType, mediaReference: mediaReference, completeOnError: true)
    let videoData: Signal<FetchMediaDataState?, NoError>
    if let video {
        videoData = fetchMediaData(context: context, userLocation: userLocation, customUserContentType: customUserContentType, mediaReference: video, completeOnError: true)
        |> map { state, _ in Optional(state) }
    } else {
        videoData = .single(nil)
    }

    return combineLatest(queue: Queue.mainQueue(), mediaData, videoData)
    |> take(until: { main, paired in
        // Stop listening once both originals arrive. Later status changes cannot trigger duplicate writes.
        if case let .data(data) = main.0, data.isComplete {
            if let paired {
                if case let .data(data) = paired, data.isComplete {
                    return SignalTakeAction(passthrough: true, complete: true)
                }
            } else {
                return SignalTakeAction(passthrough: true, complete: true)
            }
        }
        return SignalTakeAction(passthrough: true, complete: false)
    })
    |> mapToSignal { main, paired -> Signal<CameraRollUpdate, NoError> in
        var pairedPath: String?
        if let paired {
            if case let .progress(value) = paired { return .single(.progress(value * 0.95)) }
            guard case let .data(data) = paired, data.isComplete else { return .complete() }
            pairedPath = data.path
        }
        if case let .progress(value) = main.0 {
            return .single(.progress(paired == nil ? value : 0.95 + 0.05 * value))
        }
        guard case let .data(data) = main.0, data.isComplete else { return .complete() }

        let permission = Signal<Bool, NoError> { subscriber in
            DeviceAccess.authorizeAccess(to: .mediaLibrary(.save), presentationData: context.sharedContext.currentPresentationData.with { $0 }, present: { c, a in
                context.sharedContext.presentGlobalController(c, a)
            }, openSettings: context.sharedContext.applicationBindings.openSettings, { authorized in
                subscriber.putNext(authorized)
                subscriber.putCompletion()
            })
            return EmptyDisposable
        }
        return permission
        |> mapToSignal { authorized -> Signal<Bool, NoError> in
            return authorized ? validate() : .single(false)
        }
        |> mapToSignal { allowed -> Signal<CameraRollUpdate, NoError> in
            guard allowed else { return .single(.finished(false)) }
            return Signal { subscriber in
                let completion: (Bool) -> Void = { success in
                    subscriber.putNext(.finished(success))
                    subscriber.putCompletion()
                }
                if main.1, let pairedPath {
                    saveLivePhoto(image: data.path, video: pairedPath, completion: completion)
                } else {
                    saveOriginalToPhotos(path: data.path, isImage: main.1, completion: completion)
                }
                return EmptyDisposable
            }
        }
    }
    |> then(.single(.finished(false)))
    |> take(until: { update in
        if case .finished = update { return SignalTakeAction(passthrough: true, complete: true) }
        return SignalTakeAction(passthrough: true, complete: false)
    })
}

/// Keep the original bytes. No UIImage round trip or video export session.
private func saveOriginalToPhotos(path: String, isImage: Bool, completion: @escaping (Bool) -> Void) {
    DispatchQueue.global(qos: .userInitiated).async {
        let source = URL(fileURLWithPath: path)
        if isImage {
            guard let bytes = try? Data(contentsOf: source, options: .mappedIfSafe), !bytes.isEmpty else {
                completion(false)
                return
            }
            PHPhotoLibrary.shared().performChanges({
                PHAssetCreationRequest.forAsset().addResource(with: .photo, data: bytes, options: nil)
            }, completionHandler: { success, _ in completion(success) })
        } else {
            let video = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
            do {
                try FileManager.default.copyItem(at: source, to: video)
            } catch {
                try? FileManager.default.removeItem(at: video)
                completion(false)
                return
            }
            PHPhotoLibrary.shared().performChanges({
                PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: video, options: nil)
            }, completionHandler: { success, _ in
                try? FileManager.default.removeItem(at: video)
                completion(success)
            })
        }
    }
}

private func saveLivePhoto(image: String, video: String, completion: @escaping (Bool) -> Void) {
    DispatchQueue.global(qos: .userInitiated).async {
        let id = UUID().uuidString
        let input = FileManager.default.temporaryDirectory.appendingPathComponent(id + ".mp4")
        let output = FileManager.default.temporaryDirectory.appendingPathComponent(id + ".mov")
        func finish(_ success: Bool) {
            try? FileManager.default.removeItem(at: input)
            try? FileManager.default.removeItem(at: output)
            completion(success)
        }
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: image)),
              let jpeg = addAssetIdentifierToJPEG(data, assetIdentifier: id) else {
            finish(false)
            return
        }
        do {
            try FileManager.default.copyItem(at: URL(fileURLWithPath: video), to: input)
        } catch {
            finish(false)
            return
        }
        addAssetIdentifierToVideo(inputURL: input, outputURL: output, assetIdentifier: id) { success in
            guard success else { finish(false); return }
            PHPhotoLibrary.shared().performChanges({
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .photo, data: jpeg, options: nil)
                request.addResource(with: .pairedVideo, fileURL: output, options: nil)
            }, completionHandler: { saved, _ in finish(saved) })
        }
    }
}

public func copyToPasteboard(context: AccountContext, userLocation: MediaResourceUserLocation, mediaReference: AnyMediaReference) -> Signal<Void, NoError> {
    return fetchMediaData(context: context, userLocation: userLocation, mediaReference: mediaReference)
    |> mapToSignal { state, isImage -> Signal<Void, NoError> in
        if case let .data(data) = state, data.isComplete {
            return Signal<Void, NoError> { subscriber in
                let pasteboard = UIPasteboard.general

                if mediaReference.media is TelegramMediaImage {
                    if let fileData = try? Data(contentsOf: URL(fileURLWithPath: data.path), options: .mappedIfSafe) {
                        pasteboard.setData(fileData, forPasteboardType: UTType.jpeg.identifier)
                    }
                }
                subscriber.putNext(Void())
                subscriber.putCompletion()

                return EmptyDisposable
            }
        } else {
            return .complete()
        }
    }
    |> mapToSignal { _ -> Signal<Void, NoError> in return .complete() }
}

private func addAssetIdentifierToJPEG(_ imageData: Data, assetIdentifier: String) -> Data? {
    guard let source = CGImageSourceCreateWithData(imageData as CFData, nil), let uti = CGImageSourceGetType(source), CGImageSourceGetCount(source) > 0 else {
        return nil
    }

    let mutableData = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(mutableData, uti, 1, nil) else {
        return nil
    }

    var metadata = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any] ?? [:]

    var maker = metadata[kCGImagePropertyMakerAppleDictionary as String] as? [String: Any] ?? [:]
    maker["17"] = assetIdentifier
    metadata[kCGImagePropertyMakerAppleDictionary as String] = maker

    CGImageDestinationAddImageFromSource(destination, source, 0, metadata as CFDictionary)
    guard CGImageDestinationFinalize(destination) else { return nil }

    return mutableData as Data
}

private func addAssetIdentifierToVideo(inputURL: URL, outputURL: URL, assetIdentifier: String, completion: @escaping (Bool) -> Void) {
    let asset = AVAsset(url: inputURL)

    guard let exportSession = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else {
        completion(false)
        return
    }

    let identifierItem = AVMutableMetadataItem()
    identifierItem.keySpace = .quickTimeMetadata
    identifierItem.key = AVMetadataKey.quickTimeMetadataKeyContentIdentifier as NSString
    identifierItem.value = assetIdentifier as NSString

    let stillImageTimeItem = AVMutableMetadataItem()
    let keyStillImageTime = "com.apple.quicktime.still-image-time"
    let keySpaceQuickTimeMetadata = "mdta"
    stillImageTimeItem.key = keyStillImageTime as (NSCopying & NSObjectProtocol)?
    stillImageTimeItem.keySpace = AVMetadataKeySpace(rawValue: keySpaceQuickTimeMetadata)
    stillImageTimeItem.value = 0 as (NSCopying & NSObjectProtocol)?
    stillImageTimeItem.dataType = "com.apple.metadata.datatype.int8"

    exportSession.outputURL = outputURL
    exportSession.outputFileType = .mov
    exportSession.metadata = [identifierItem, stillImageTimeItem]
    exportSession.shouldOptimizeForNetworkUse = true

    exportSession.exportAsynchronously {
        completion(exportSession.status == .completed)
    }
}
