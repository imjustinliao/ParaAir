import Foundation
import StreamDriveCore

/// What a person reads first. `HomePresentation` decides the state, its actions and its full wording; this puts that into
/// a title of a few words and at most one short line, and keeps the full wording for when someone opens the details. It
/// never changes an action, and wording it doesn't know passes through, so nothing the app says can be lost here.
struct HomeGlance: Equatable {
    /// Something that needs attention: a few words, and the full text when they leave something out.
    struct Item: Equatable, Identifiable {
        var id: String
        var title: String
        var more: String?
        var tone: HomePresentation.Tone
        var action: HomePresentation.Action?
        var actionTitle: String?

        /// Where it is managed in Settings, when it isn't fixed on the spot.
        var page: SettingsPage?
        /// That page says the same thing in full, so it can be opened without explaining here first.
        var pageExplains: Bool { ["billing", "account-deletion", "index-backup"].contains(id) }
    }

    var title: String
    var line: String?
    /// The full wording, behind `moreTitle`.
    var more: String?
    var moreTitle = "Details"
    /// The details open by themselves: someone tried the step once and it didn't take.
    var opensDetails = false
    /// What to do about it, in order, when it takes more than one click.
    var steps: [String] = []
    /// The state is the next step of setting a drive up (allow it, give it storage), not something that went wrong: it gets
    /// setup's one-question screen, and no warning symbol.
    var isNextStep = false
    var items: [Item] = []
    /// A good-news note that belongs with the drive's details ("… is in Finder's Favorites.").
    var note: String?

    static func make(_ presentation: HomePresentation, _ input: HomeInputs) -> HomeGlance {
        var presentation = presentation
        presentation.status.detail = named(presentation.status.detail)
        for index in presentation.notices.indices { presentation.notices[index].text = named(presentation.notices[index].text) }
        var result = status(presentation, input)
        result.isNextStep = !input.mounted && input.otherDrives.isEmpty
            && (presentation.offersCheckAgain || [HomePresentation.startTrialTitle, HomePresentation.choosePlanTitle,
                                                  HomePresentation.volumesApprovalTitle].contains(presentation.status.title))
        for notice in presentation.notices {
            switch notice.id {
            case "sidebar":
                result.note = notice.text
            case "upload-waiting" where result.line == nil && presentation.drives.isEmpty:
                result.line = notice.text.trimmingCharacters(in: ["."])
            // What macOS said about this attempt explains the state above it, so it reads there, not as a second problem.
            case "mount" where presentation.drives.isEmpty && (input.mounting || input.mountFailed):
                result.more = [notice.text, result.more].compactMap { $0 }.joined(separator: "\n\n")
            // The drive's own row carries why it needs attention.
            case let id where id.hasPrefix("drive-") && presentation.drives.contains { "drive-" + $0.id == id && $0.issue != nil }:
                break
            default:
                result.items.append(item(notice, input))
            }
        }
        return result
    }

    /// Messages written elsewhere (renewal, the command line's, the service's) know the Settings window by its older name.
    static func named(_ text: String) -> String {
        text.replacingOccurrences(of: "Storage Settings", with: "Settings").replacingOccurrences(of: "Storage settings", with: "Settings")
    }

    // MARK: - Buttons

    /// An action in one or two words, with its symbol. The presentation's own title stays its tooltip and spoken name.
    static func button(_ action: HomePresentation.Action, _ title: String) -> (label: String, symbol: String?) {
        switch action {
        case .openInFinder: ("Open", "folder")
        case .openSystemSettings: ("Open Settings", "gearshape")
        case .openLoginItems: ("Allow", "checkmark.shield")
        case .signInAgain: ("Sign In", "person.crop.circle")
        case .addStorage: ("Set Up", "plus")
        case .createDrive: ("Create", "plus")
        case .connectDrive: ("Connect", "bolt.horizontal")
        case .choosePlan: (title.contains("Trial") ? "Start Trial" : "Choose Plan", nil)
        case .reviewChanges: ("Review", nil)
        case .showOtherCopies: ("Show", nil)
        case .removeFromList: ("Remove", nil)
        case .updateApp: ("Update", "arrow.down")
        }
    }

    /// A billing action in two words.
    static func button(_ control: CloudBillingPresentation.Control) -> String {
        control.action == .choosePlan ? button(.choosePlan, control.title).label : control.title.trimmingCharacters(in: ["…"])
    }

    // MARK: - The state

    private static func status(_ presentation: HomePresentation, _ input: HomeInputs) -> HomeGlance {
        let status = presentation.status
        func say(_ title: String, _ line: String? = nil, more: String? = status.detail, _ moreTitle: String = "Details") -> HomeGlance {
            HomeGlance(title: title, line: line, more: more == line ? nil : more, moreTitle: moreTitle)
        }
        let switchLine = "Switch on “\(ExtensionSetupGuidance.switchName)” in System Settings."
        // A summary of several drives is already short; the rows below say the rest.
        if !presentation.drives.isEmpty, !presentation.showsPrimary { return say(status.title, more: status.tone == .problem ? status.detail : nil) }

        switch status.title {
        case "Connected": return say("Connected", more: nil)
        case "Connecting…", "Creating your drive…": return say(status.title, more: nil)
        case "Checking System Settings…", "Checking storage access…", "Checking plan and usage…": return say("Checking…", more: nil)
        case "Not connected": return say("Not connected", more: nil)
        case "Not set up yet": return say("Set up your drive", "Use ParaAir Cloud or your own storage.", "How it works")
        case "Storage added": return say("Storage is ready", "Create a drive to see it in Finder.", more: nil)
        case "Storage access interrupted": return say("Sign in again", "Some files can’t open until you do.")
        case "Storage access needed": return say("Sign in again", "Your drive can’t reach its storage.")
        case "Connected, read-only": return say("Read-only", "New changes don’t upload.")
        case "Read-only on this Mac": return say("Read-only", "\(input.ownedElsewhere ?? "Another Mac") is using this drive.")
        case HomePresentation.noStorageTitle:
            // Only the owner can start a plan; anyone else is sent to them.
            let line = presentation.primary.action != .choosePlan ? "Ask the owner to choose a plan."
                : input.cloudUsage?.workspace?.billing?.trialDays != nil ? "Start your free trial to add files." : "Choose a plan to add files."
            return say("No storage yet", line)
        case HomePresentation.startTrialTitle: return say(status.title, "Nothing is charged before it ends.")
        case HomePresentation.choosePlanTitle: return say(status.title, "Your drive needs storage first.")
        case HomePresentation.updateRequiredTitle: return say(status.title, "This version no longer works with ParaAir Cloud.")
        case HomePresentation.volumesApprovalTitle: return say("Allow ParaAir", "Turn it on once in Login Items.", "Why this is needed")
        case HomePresentation.offAfterUpdateTitle:
            return say("Turn ParaAir back on", "macOS switched it off during the update.", "Show me how")
        case "ParaAir’s switch is off again": return say("Turn ParaAir back on", "macOS switched it off.", "Show me how")
        case "Turn on ParaAir in System Settings": return say("Turn on ParaAir", switchLine, "Show me how")
        case "That switch didn’t save":
            var result = say("Not on yet", "Use the switch pictured here.", "Show me how")
            result.opensDetails = true
            return result
        case "macOS hasn’t listed ParaAir yet": return say("Reopen ParaAir", "macOS hasn’t found it yet.")
        case "Another copy of ParaAir is installed": return say("Two copies found", "Keep the one in Applications.")
        case "System Settings didn’t answer": return say("Couldn’t check", "Try again in a moment.", more: nil)
        default:
            if input.mountFailed, presentation.offersTryAgain {
                var result = say("Couldn’t connect", "macOS didn’t open the drive.", "How to fix it")
                result.steps = ["Open System Settings.", "Turn “\(ExtensionSetupGuidance.switchName)” off, then on again.", "Come back and choose Retry."]
                return result
            }
            let (first, rest) = split(status.detail)
            return say(status.title, first, more: rest == nil ? nil : status.detail)
        }
    }

    // MARK: - What needs attention

    private static func item(_ notice: HomePresentation.Notice, _ input: HomeInputs) -> Item {
        let activity = input.uploadActivity
        func changes(_ count: Int?) -> String { count == 1 ? "1 change" : "\(count ?? 0) changes" }
        let short: String?
        switch notice.id {
        case "folder": short = "A drive didn’t connect at login"
        case "renewal": short = "Couldn’t renew your sign-in"
        case "account-deletion": short = "Account deletion is scheduled"
        case "read-only": short = "Read-only"
        case "owned-elsewhere": short = input.ownedElsewhere.map { "\($0) is using this drive" }
        case "upload-elsewhere": short = "\(changes(activity?.blockedElsewhere)) can’t upload"
        case "upload-access": short = "\(changes(activity?.blockedAccess)) not allowed"
        case "upload-failing": short = activity?.failure.map { "Couldn’t upload \(UploadNotices.files($0.count))" }
        case "upload-sign-in": short = activity.map { "Sign in to upload \(UploadNotices.files($0.blockedAuth))" }
        case "upload-quota": short = "Storage is full"
        case "upload-conflicts": short = activity.map { $0.conflicts == 1 ? "1 file has two versions" : "\($0.conflicts) files have two versions" }
        case "index-backup": short = "Backup didn’t finish"
        case "other-copies": short = "Another copy of ParaAir found"
        case "update-required": short = "Update to use ParaAir Cloud"
        case "selected-mount-failed": short = input.driveName.map { "\($0) couldn’t connect" }
        case "selected-needs-volumes-approval", "other-needs-volumes-approval": short = "Allow ParaAir in Login Items"
        default: short = nil
        }
        // Anything else (an error, a message from macOS, billing) leads with its own first sentence, in its own words.
        let title = short ?? split(notice.text).first.trimmingCharacters(in: ["."])
        let page: SettingsPage? = switch notice.id {
        case "billing", "upload-quota", "read-only": .plan
        case "account-deletion", "upload-sign-in": .account
        case "index-backup": .drive
        case "renewal": input.storageKind == .paraairCloud ? .account : .storage
        default: nil
        }
        return Item(id: notice.id, title: title, more: title == notice.text.trimmingCharacters(in: ["."]) ? nil : notice.text,
                    tone: notice.tone, action: notice.action, actionTitle: notice.actionTitle, page: page)
    }

    /// The first sentence, and the rest when there is one.
    static func split(_ text: String) -> (first: String, rest: String?) {
        var found: String?
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { sentence, _, _, stop in
            found = sentence?.trimmingCharacters(in: .whitespacesAndNewlines); stop = true
        }
        guard let first = found, !first.isEmpty, first.count < text.count else { return (text, nil) }
        let rest = text.dropFirst(first.count).trimmingCharacters(in: .whitespacesAndNewlines)
        return (first, rest.isEmpty ? nil : rest)
    }
}
