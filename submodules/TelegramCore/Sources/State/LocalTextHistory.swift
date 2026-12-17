import Foundation
import Postbox
import SwiftSignalKit

/// One entry per opted-in peer in the receiving account's own Postbox. The live
/// message already holds the latest text. Copy it only at a server deletion,
/// in the same transaction, before the original and its global id are removed.
public enum LocalTextHistory {
    public struct Row: Codable, Equatable {
        public let id: Int32
        public let timestamp: Int32
        public let text: String
    }

    private struct Archive: Codable {
        let boundary: Int64
        let newestId: Int32
        let since: Int32
        var rows: [Row]
    }

    private static func key(_ peerId: PeerId) -> ValueBoxKey {
        return ValueBoxKey("sg.localText.v1.\(peerId.toInt64())")
    }

    public static func allowed(_ data: CachedPeerData?) -> Bool {
        if let user = data as? CachedUserData {
            return user.autoremoveTimeout == .known(nil) && !user.flags.contains(.copyProtectionEnabled) && !user.flags.contains(.myCopyProtectionEnabled)
        } else if let group = data as? CachedGroupData {
            return group.autoremoveTimeout == .known(nil)
        } else if let channel = data as? CachedChannelData {
            return channel.autoremoveTimeout == .known(nil)
        }
        return false
    }

    private static func available(_ transaction: Transaction, _ peerId: PeerId) -> Bool {
        guard let peer = transaction.getPeer(peerId), !peer.isCopyProtectionEnabled,
              allowed(transaction.getPeerCachedData(peerId: peerId)) else { return false }
        if let user = peer as? TelegramUser {
            return user.botInfo == nil
        } else if let channel = peer as? TelegramChannel, case .group = channel.info {
            return !channel.isForumOrMonoForum
        }
        return peer is TelegramGroup
    }

    public static func status(account: Account, peerId: PeerId) -> Signal<(enabled: Bool, available: Bool), NoError> {
        return account.postbox.transaction { transaction in
            return (transaction.getPreferencesEntry(key: key(peerId)) != nil, available(transaction, peerId))
        }
    }

    public enum Action {
        case enable
        case clear
        case disable
    }

    public static func update(account: Account, peerId: PeerId, action: Action) -> Signal<Bool, NoError> {
        let now = account.network.getApproximateRemoteTimestamp()
        return account.postbox.transaction { transaction in
            let entryKey = key(peerId)
            let current = transaction.getPreferencesEntry(key: entryKey)
            switch action {
            case .disable:
                transaction.setPreferencesEntry(key: entryKey, value: nil)
                return true
            case .clear:
                guard current != nil else { return true }
            case .enable:
                guard peerId != account.peerId, available(transaction, peerId) else { return false }
                guard current == nil else { return true }
            }
            // Stable ids are allocated on local insertion and retained on edit.
            // Also exclude older server history fetched into a hole after opt-in.
            var top = transaction.getTopPeerMessageId(peerId: peerId, namespace: Namespaces.Message.Cloud)?.id ?? 0
            if let previous = current?.get(Archive.self) {
                top = max(top, previous.newestId, previous.rows.map { $0.id }.max() ?? 0)
            }
            let archive = Archive(boundary: Int64(transaction.reserveMessageStableId()), newestId: top, since: now, rows: [])
            transaction.setPreferencesEntry(key: entryKey, value: PreferencesEntry(archive))
            return true
        }
    }

    public static func rows(account: Account, peerId: PeerId) -> Signal<[Row], NoError> {
        let entryKey = key(peerId)
        return account.postbox.preferencesView(keys: [entryKey])
        |> map { view in
            return view.values[entryKey]?.get(Archive.self)?.rows ?? []
        }
    }

    public static func visibleRows(_ rows: [Row], peerId: PeerId, present: Set<MessageIndex>, hasEarlier: Bool, hasLater: Bool) -> [MessageIndex: String] {
        let liveIds = Set(present.map { $0.id })
        let lower = present.min()
        let upper = present.max()
        var saved: [MessageIndex: String] = [:]
        for row in rows {
            let id = MessageId(peerId: peerId, namespace: Namespaces.Message.Cloud, id: row.id)
            let index = MessageIndex(id: id, timestamp: row.timestamp)
            if liveIds.contains(id) { continue }
            if hasEarlier, let lower, index < lower { continue }
            if hasLater, let upper, index > upper { continue }
            saved[index] = row.text
        }
        return saved
    }

    static func capture(transaction: Transaction, ids: [MessageId]) {
        let cloud = ids.filter { $0.namespace == Namespaces.Message.Cloud && $0.id > 0 && $0.peerId.namespace != Namespaces.Peer.SecretChat }
        for (peerId, batch) in Dictionary(grouping: cloud, by: { $0.peerId }) {
            let entryKey = key(peerId)
            guard var archive = transaction.getPreferencesEntry(key: entryKey)?.get(Archive.self),
                  available(transaction, peerId) else { continue }
            var known = Set(archive.rows.map { $0.id })
            let count = archive.rows.count
            for id in batch {
                guard id.id > archive.newestId, known.insert(id.id).inserted,
                      let message = transaction.getMessage(id),
                      Int64(message.stableId) > archive.boundary, message.timestamp >= archive.since,
                      message.flags.contains(.Incoming), !message.text.isEmpty, message.media.isEmpty,
                      message.groupingKey == nil, message.adAttribute == nil, !message.isCopyProtected(),
                      message.minAutoremoveOrClearTimeout == nil, !message.isEphemeral,
                      message.activeEphemeralReplacementMessage == nil else { continue }
                archive.rows.append(Row(id: id.id, timestamp: message.timestamp, text: message.text))
            }
            if archive.rows.count != count {
                transaction.setPreferencesEntry(key: entryKey, value: PreferencesEntry(archive))
            }
        }
    }
}
