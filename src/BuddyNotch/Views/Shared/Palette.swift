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

let secondary = Color.white.opacity(0.55)
let tertiary  = Color.white.opacity(0.35)
let amber     = Color(red: 1.0, green: 0.72, blue: 0.32)
let notchAmber = amber
let island    = Animation.spring(response: 0.38, dampingFraction: 0.78)
