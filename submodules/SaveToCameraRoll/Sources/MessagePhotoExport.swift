import AccountContext
import DeviceAccess
import Foundation
import Photos
import SwiftSignalKit
import TelegramCore

/// Use the same gate for the gallery and chat menu, including timers longer than 60 seconds.
public func canExportMessageMedia(_ message: EngineRawMessage, peerProtected: Bool) -> Bool {
    guard message.id.peerId.namespace != Namespaces.Peer.SecretChat,
          message.id.namespace == Namespaces.Message.Cloud, message.adAttribute == nil else { return false }
    return PhotoExportPolicy(
        protected: peerProtected || message.isCopyProtected() || message.containsSecretMedia,
        hasTimer: message.minAutoremoveOrClearTimeout != nil,
        ephemeral: message.isEphemeral,
        expired: message.media.contains { $0 is TelegramMediaExpiredContent },
        paid: message.paidContent != nil,
        invoice: message.media.contains { $0 is TelegramMediaInvoice }
    ).allowsExport
}

/// Only return the attachment selected by the user. Do not substitute a thumbnail or an album neighbor.
public func exportablePhotoReference(_ message: EngineRawMessage, peerProtected: Bool, selected: AnyMediaReference? = nil) -> AnyMediaReference? {
    guard canExportMessageMedia(message, peerProtected: peerProtected) else { return nil }
    let candidates = message.effectiveMedia.filter { media in
        if let selected, !media.isEqual(to: selected.media) { return false }
        if let image = media as? TelegramMediaImage {
            return largestImageRepresentation(image.representations) != nil
        } else if let file = media as? TelegramMediaFile {
            return !file.isSticker && !file.isAnimated && (file.isVideo || file.mimeType.hasPrefix("image/") || file.mimeType.hasPrefix("video/"))
        }
        return false
    }
    guard candidates.count == 1, let media = candidates.first else { return nil }
    return .message(message: MessageReference(message), media: media)
}

/// Revalidate against local Telegram state before fetching and after the system permission prompt.
/// A completion without a successful Photos write (including a failed fetch) is a failure.
public func saveMessageToPhotos(context: AccountContext, id: EngineMessage.Id, reference: AnyMediaReference) -> Signal<Bool, NoError> {
    func allowed() -> Signal<Bool, NoError> {
        return context.engine.data.get(
            TelegramEngine.EngineData.Item.Messages.Message(id: id),
            TelegramEngine.EngineData.Item.Peer.Peer(id: id.peerId)
        )
        |> map { message, peer in
            guard let message, let peer else { return false }
            return exportablePhotoReference(message._asMessage(), peerProtected: peer.isCopyProtectionEnabled, selected: reference) != nil
        }
    }

    return allowed()
    |> mapToSignal { permitted -> Signal<Bool, NoError> in
        guard permitted else { return .single(false) }
        return fetchMediaData(context: context, userLocation: .peer(id.peerId), mediaReference: reference, completeOnError: true)
        |> filter { state, _ in
            if case let .data(data) = state { return data.isComplete }
            return false
        }
        |> take(1)
        |> deliverOnMainQueue
        |> mapToSignal { state, isImage -> Signal<Bool, NoError> in
            guard case let .data(data) = state else { return .single(false) }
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
            |> mapToSignal { granted -> Signal<Bool, NoError> in
                return granted ? allowed() : .single(false)
            }
            |> mapToSignal { stillAllowed -> Signal<Bool, NoError> in
                guard stillAllowed else { return .single(false) }
                return Signal { subscriber in
                    saveOriginalToPhotos(path: data.path, isImage: isImage) { success in
                        subscriber.putNext(success)
                        subscriber.putCompletion()
                    }
                    return EmptyDisposable
                }
            }
        }
    }
    |> then(.single(false))
    |> take(1)
}

/// Share the original-byte writer with saveToCameraRoll. No UIImage round trip or video export session.
func saveOriginalToPhotos(path: String, isImage: Bool, completion: @escaping (Bool) -> Void) {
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
