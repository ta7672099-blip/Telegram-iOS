import AccountContext
import Foundation
import SwiftSignalKit
import TelegramCore

/// Use the same gate for the gallery and chat menu, including timers longer than 60 seconds.
public func canExportMessageMedia(_ message: EngineRawMessage, peerProtected: Bool) -> Bool {
    guard message.id.peerId.namespace != Namespaces.Peer.SecretChat,
          message.id.namespace == Namespaces.Message.Cloud, message.adAttribute == nil else { return false }
    return PhotoExportPolicy(
        protected: peerProtected || message.isCopyProtected() || message.containsSecretMedia,
        hasTimer: message.minAutoremoveOrClearTimeout != nil,
        ephemeral: message.isEphemeral || message.activeEphemeralReplacementMessage != nil,
        expired: message.media.contains { $0 is TelegramMediaExpiredContent },
        paid: message.paidContent != nil,
        invoice: message.media.contains { $0 is TelegramMediaInvoice }
    ).allowsExport
}

/// Only return the attachment selected by the user. Do not substitute a thumbnail or an album neighbor.
public func exportablePhotoReference(_ message: EngineRawMessage, peerProtected: Bool, selected: AnyMediaReference? = nil) -> AnyMediaReference? {
    guard canExportMessageMedia(message, peerProtected: peerProtected) else { return nil }
    // HLS options are actual alternative video resources of the chosen attachment.
    if let selected, let variant = selected.media as? TelegramMediaFile, variant.isVideo,
       !variant.isSticker, !variant.isAnimated, message.effectiveMedia.contains(where: { media in
           guard let base = media as? TelegramMediaFile, base.isVideo, !base.isSticker else { return false }
           return base.alternativeRepresentations.contains { $0.isEqual(to: variant) }
       }) {
        return .message(message: MessageReference(message), media: variant)
    }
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
public func saveMessageToPhotos(context: AccountContext, id: EngineMessage.Id, reference: AnyMediaReference, progress: ((Float) -> Void)? = nil) -> Signal<Bool, NoError> {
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
        var video: AnyMediaReference?
        if let image = reference.media as? TelegramMediaImage, let paired = image.video,
           case let .message(messageReference, _) = reference {
            video = .message(message: messageReference, media: paired)
        }
        return saveToCameraRoll(context: context, userLocation: .peer(id.peerId), customUserContentType: nil, mediaReference: reference, video: video, validate: allowed)
        |> deliverOnMainQueue
        |> mapToSignal { event -> Signal<Bool, NoError> in
            switch event {
            case let .progress(value):
                progress?(value)
                return .complete()
            case let .finished(success):
                return .single(success)
            }
        }
    }
}
