import AppKit
import SwiftUI
import CoreAudio
import AudioToolbox
import IOKit.ps
import IOKit.pwr_mgt
import CoreMediaIO
import UniformTypeIdentifiers
import ApplicationServices
import Security
import EventKit
import Foundation
import SQLite3
import QuickLookThumbnailing

/// Every feature that can be turned off in the settings window (all on by default).
enum Feature: String, CaseIterable, Identifiable {
    case permissions, questions, autoApprove, recap, keepAwake, arrival
    case clipboard, copyEcho, shelfDrop, screenshots
    case volumeHUD, battery, capsLock
    case lightPermission, lightLevels, sounds
    case pasteEcho, systemHUD, appNotices
    case meetingSoon, instantShots, airdropCord
    case dictation
    case allScreens, hideFullscreen
    var id: String { rawValue }
    var title: String {
        switch self {
        case .permissions: return "Répondre aux permissions depuis l'encoche"
        case .questions: return "Répondre aux questions de Claude"
        case .autoApprove: return "Bouton « Toujours » (auto-approve)"
        case .recap: return "Récap de fin de tâche"
        case .arrival: return "Animation quand un agent se lance"
        case .keepAwake: return "Garder le Mac éveillé pendant qu'un agent travaille"
        case .clipboard: return "Historique du presse-papiers"
        case .copyEcho: return "Animation à chaque copie"
        case .shelfDrop: return "Zone de dépôt pour l'étagère"
        case .screenshots: return "Corde à captures d'écran"
        case .volumeHUD: return "Volume et luminosité"
        case .battery: return "Batterie (faible, branchement)"
        case .capsLock: return "Verrouillage majuscules"
        case .lightPermission: return "Lumière quand un agent attend"
        case .lightLevels: return "Lumière pour volume, luminosité…"
        case .sounds: return "Sons"
        case .pasteEcho: return "Animation des raccourcis ⌘ (coller, enregistrer, tout sélectionner…)"
        case .systemHUD: return "Remplacer le HUD volume / luminosité de macOS"
        case .appNotices: return "Afficher les notifications des apps dans l'encoche"
        case .meetingSoon: return "Prochaine réunion sous la caméra (15 min avant)"
        case .instantShots: return "Captures instantanées (sans la vignette macOS de 5 s)"
        case .airdropCord: return "Fichiers AirDrop reçus sur la corde"
        case .dictation: return "Dictée : maintiens ⌥ droite, parle, relâche"
        case .allScreens: return "Sur tous les écrans : l'île suit la souris d'un écran à l'autre"
        case .hideFullscreen: return "Masquer quand une app est en plein écran (sauf si un agent attend)"
        }
    }
    static let sections: [(String, [Feature])] = [
        ("Agents", [.permissions, .questions, .autoApprove, .arrival, .recap, .keepAwake]),
        ("Fichiers et copies", [.clipboard, .copyEcho, .shelfDrop, .screenshots, .instantShots, .airdropCord]),
        ("Indicateurs", [.volumeHUD, .battery, .capsLock, .meetingSoon]),
        ("Écrans", [.allScreens, .hideFullscreen]),
        ("Lumière et sons", [.lightPermission, .lightLevels, .sounds]),
        ("Système (demande l'accès Accessibilité)", [.pasteEcho, .systemHUD, .appNotices, .dictation]),
    ]
}

enum LightStyle: String, CaseIterable {
    case bar, outline, halo, off
    var title: String {
        switch self {
        case .bar: return "Barre + contour"
        case .outline: return "Contour"
        case .halo: return "Halo"
        case .off: return "Aucune"
        }
    }
}

enum LightTheme: String, CaseIterable {
    case amber, pink, violet, blue, green, rainbow
    var title: String {
        switch self {
        case .amber: return "Ambre"
        case .pink: return "Rose"
        case .violet: return "Violet"
        case .blue: return "Bleu"
        case .green: return "Vert"
        case .rainbow: return "Arc-en-ciel"
        }
    }
    /// Colour at time t (rainbow cycles its hue).
    func color(_ t: Double) -> Color {
        switch self {
        case .amber: return notchAmber
        case .pink: return Color(red: 1, green: 0.35, blue: 0.65)
        case .violet: return Color(red: 0.65, green: 0.45, blue: 1)
        case .blue: return Color(red: 0.3, green: 0.65, blue: 1)
        case .green: return Color(red: 0.25, green: 0.9, blue: 0.5)
        case .rainbow: return Color(hue: (t / 6).truncatingRemainder(dividingBy: 1), saturation: 0.75, brightness: 1)
        }
    }
}

enum OpenMode: String, CaseIterable { case instant, delay, click
    var title: String {
        switch self {
        case .instant: return "Ouverture immédiate au survol"
        case .delay:   return "Ouverture au survol avec délai"
        case .click:   return "Ouverture au clic"
        }
    }
    /// In the right-click menu, under "Ouverture du notch".
    var short: String {
        switch self {
        case .instant: return "Au survol, tout de suite"
        case .delay:   return "Au survol, après un court délai"
        case .click:   return "Au clic"
        }
    }
}
