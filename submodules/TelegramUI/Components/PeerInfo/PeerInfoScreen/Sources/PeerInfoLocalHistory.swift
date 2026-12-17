import Foundation
import Display
import AccountContext
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AlertComponent

func supportsLocalTextHistory(_ peer: EnginePeer) -> Bool {
    switch peer {
    case let .user(user):
        return user.botInfo == nil
    case .legacyGroup:
        return true
    case let .channel(channel):
        if case .group = channel.info {
            return !channel.isForumOrMonoForum
        }
        return false
    default:
        return false
    }
}

extension PeerInfoScreenNode {
    func openLocalTextHistory(peerId: EnginePeer.Id) {
        let account = self.context.account
        let _ = (LocalTextHistory.status(account: account, peerId: peerId)
        |> deliverOnMainQueue).startStandalone(next: { [weak self] status in
            guard let self else { return }
            let title = "Локальная история"
            var actions: [AlertScreen.Action] = []
            let text: String
            if status.enabled {
                text = (status.available ? "Включена." : "Сохранение приостановлено.") + " Очистка удалит местные копии из этого чата. Новые входящие тексты будут сохраняться, пока история включена и в чате нет таймера или защиты."
                actions.append(.init(title: "Очистить локальную историю", type: .destructive, action: {
                    let _ = LocalTextHistory.update(account: account, peerId: peerId, action: .clear).startStandalone()
                }))
                actions.append(.init(title: "Выключить и очистить", type: .destructive, action: {
                    let _ = LocalTextHistory.update(account: account, peerId: peerId, action: .disable).startStandalone()
                }))
            } else if status.available {
                text = "После включения новые входящие тексты этого чата останутся на этом устройстве, даже если собеседник удалит их для всех. Вложения и исчезающие сообщения не сохраняются. Ранее удалённые сообщения восстановить нельзя."
                actions.append(.init(title: "Включить", type: .default, action: { [weak self] in
                    let _ = (LocalTextHistory.update(account: account, peerId: peerId, action: .enable)
                    |> deliverOnMainQueue).startStandalone(next: { [weak self] enabled in
                        if !enabled {
                            self?.openLocalTextHistory(peerId: peerId)
                        }
                    })
                }))
            } else {
                text = "История недоступна при автоудалении, защите содержимого или пока настройки чата не загружены."
            }
            actions.append(.init(title: self.presentationData.strings.Common_Cancel))
            let screen = AlertScreen(context: self.context, configuration: .init(actionAlignment: .vertical), title: title, text: text, actions: actions)
            self.controller?.present(screen, in: .window(.root))
        })
    }
}
