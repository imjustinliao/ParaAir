import SwiftUI
import AppKit
import StreamDriveCore

/// The subscription lines under the plan size: what is billed and the one date that matters now.
struct CloudBillingRows: View {
    let billing: CloudBillingPresentation

    var body: some View {
        if let summary = billing.summary {
            LabeledContent(billing.summaryLabel) { Text(summary).multilineTextAlignment(.trailing) }
        }
        if let date = billing.date {
            LabeledContent(date.label) { Text(date.value).monospacedDigit() }
        }
    }
}

/// Billing buttons. A prominent one appears only when the workspace needs it to keep its plan or its files.
struct CloudBillingButtons: View {
    let controls: [CloudBillingPresentation.Control]
    var allowsProminence = true
    var disabled = false
    /// The first one is what the page is for, whatever the workspace needs.
    var leads = false
    let perform: (CloudBillingPresentation.Action) -> Void

    var body: some View {
        ForEach(controls) { control in
            if (control.prominent || leads && control == controls.first) && allowsProminence {
                AirButton(control.title, label: HomeGlance.button(control)) { perform(control.action) }.buttonStyle(.airProminent).disabled(disabled)
            } else {
                AirButton(control.title, label: HomeGlance.button(control)) { perform(control.action) }.disabled(disabled)
            }
        }
    }
}

/// Choose a plan, read the checkout terms and agree, then pay in the browser. Prices, the merchant of record and the
/// terms come from the service's offer (`GET /v1/billing/offer`), so the box shows exactly what checkout records and
/// charges. The terms box and its two unticked boxes come before any checkout opens (subscription policy 7.1,
/// Appendix E1), and fit the sheet without scrolling. While a payment page is open the sheet shows it, never a second
/// checkout.
struct CloudPlanSheet: View {
    enum Step: Equatable { case choose, review }

    @ObservedObject var model: CloudAccountModel
    /// The drive's team members, whose list can arrive after the sheet opened (or after the terms loaded).
    @ObservedObject private var members: CloudMembersModel
    @State private var step: Step
    @State private var plan: ParaAirCloudBilling.Plan
    @State private var interval: ParaAirCloudBilling.Interval
    @State private var seats: Int
    @State private var teamWorkspaceID: String?
    /// The one consent box: automatic renewal and the Terms and the policy together (operator decision 2026-10-27).
    @State private var agrees: Bool
    @State private var showsFullTerms = false
    @State private var confirmingStartOver = false
    /// The person picked a plan or set the seats: an offer arriving later doesn't change them.
    @State private var planChosen: Bool
    @State private var seatsChosen: Bool

    /// The arguments past `model` set a starting state for the offscreen snapshot harness.
    init(model: CloudAccountModel, step: Step = .choose, plan: ParaAirCloudBilling.Plan? = nil, interval: ParaAirCloudBilling.Interval = .month,
         seats: Int? = nil, agreed: Bool = false, fullTerms: Bool = false) {
        self.model = model
        _members = ObservedObject(wrappedValue: model.members)
        let choice = model.planChoice
        _step = State(initialValue: step)
        // A team drive starts on Team for its team, when Team can be bought for it.
        _plan = State(initialValue: plan ?? CloudPlanChoice.initialPlan(choice, driveKind: model.workspace?.kind))
        _interval = State(initialValue: interval)
        _seats = State(initialValue: seats ?? CloudPlanChoice.defaultSeats(choice.team.workspaces.first, members: model.members.members))
        _planChosen = State(initialValue: plan != nil)
        _seatsChosen = State(initialValue: seats != nil)
        _teamWorkspaceID = State(initialValue: choice.team.workspaces.first?.id)
        _agrees = State(initialValue: agreed)
        _showsFullTerms = State(initialValue: fullTerms)
    }

    private var choice: CloudPlanChoice { model.planChoice }
    private var target: ParaAirCloudMe.Workspace? {
        let option = choice.option(plan)
        return option.workspaces.first { plan == .personal || $0.id == teamWorkspaceID } ?? option.workspaces.first
    }
    private var working: Bool { model.checkout == .working }
    private var loadedOffer: ParaAirCloudBillingOffer? {
        if case .loaded(let offer) = model.offer { return offer }
        return nil
    }
    /// With the target workspace, so the quote includes the free trial its first checkout starts with.
    private var selection: ParaAirCloudOfferRequest {
        ParaAirCloudOfferRequest(plan: plan, interval: interval, seats: plan == .team ? seats : 1, workspaceID: target?.id)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Air.Space.xl) {
            if case .opened = model.checkout {
                opened
            } else if step == .review, let target {
                review(target)
            } else {
                choose
            }
            LegalLinksRow(pages: LegalLinks.plans)
        }
        .padding(Air.Space.xxl)
        .frame(width: 600, alignment: .leading)
        .airSurface()
        .onChange(of: model.quote) { _, _ in agrees = false }
        .onChange(of: model.offer) { _, _ in adoptOffer() }
        .onChange(of: teamWorkspaceID) { _, _ in adoptSeats() }
        .onChange(of: members.members) { _, _ in adoptSeats() }
        .confirmationDialog("Start over with a new payment page?", isPresented: $confirmingStartOver, titleVisibility: .visible) {
            Button("Start Over") { step = .choose; model.startOver() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Use this if you closed the payment page without paying. When you continue to payment again, the page you opened "
                 + "before stops working, so you can’t pay twice.")
        }
    }

    /// The offer arrived after the sheet opened: start on the plan for the drive's own workspace when it is on sale
    /// (else one that is), and on the first team that can buy one, the drive's team first.
    private func adoptOffer() {
        let other: ParaAirCloudBilling.Plan = plan == .personal ? .team : .personal
        if !planChosen { plan = CloudPlanChoice.initialPlan(choice, driveKind: model.workspace?.kind) }
        else if !choice.option(plan).available, choice.option(other).available { plan = other }
        if teamWorkspaceID == nil || !choice.team.workspaces.contains(where: { $0.id == teamWorkspaceID }) {
            teamWorkspaceID = choice.team.workspaces.first?.id
        }
        adoptSeats()
    }

    /// Seats start at what the chosen team's members use, until the person sets them, also when the members list
    /// arrives later. Terms already on screen were for the old count, so they are asked for again and the box unticked
    /// (review 2026-11-26): the service refuses fewer seats than members.
    private func adoptSeats() {
        guard let next = CloudPlanChoice.adoptedSeats(seats, chosen: seatsChosen,
                                                      team: choice.team.workspaces.first { $0.id == teamWorkspaceID },
                                                      members: members.members) else { return }
        seats = next
        if step == .review, plan == .team {
            agrees = false
            model.loadQuote(selection, force: true)
        }
    }

    private func header(_ title: String, _ detail: String?) -> some View {
        VStack(alignment: .leading, spacing: Air.Space.sm) {
            Text(title).airDisplay(Air.Size.title).foregroundStyle(Air.ink)
            if let detail { Text(detail).foregroundStyle(Air.quiet).fixedSize(horizontal: false, vertical: true) }
        }
        .accessibilityElement(children: .combine)
    }

    /// "Sold by Link, our reseller." or "Sold by Parafield Inc.", from the offer (policy 2.2).
    static func seller(_ offer: ParaAirCloudBillingOffer) -> String {
        let text = "Sold by \(offer.merchant.name)\(offer.merchant.reseller ? ", our reseller" : "")"
        return text.hasSuffix(".") ? text : text + "."
    }

    /// "Starts with a 7-day free trial." for a workspace whose first checkout starts one (`/v1/me` billing.trialDays).
    static func trialLine(_ days: Int?) -> String? { days.map { "Starts with a \($0)-day free trial." } }

    // MARK: Choose

    @ViewBuilder private var choose: some View {
        if let offer = loadedOffer {
            header("Choose a plan", Self.trialLine(target?.billing?.trialDays))
            if offer.sells(.personal) || offer.sells(.team) {
                cards(offer)
            } else {
                Text("Plans can’t be bought right now.").foregroundStyle(Air.quiet)
                HStack { Spacer(); Button("Close", role: .cancel) { model.closePlans() }.keyboardShortcut(.cancelAction) }
            }
        } else {
            header("Choose a plan", nil)
            if case .failed(let message) = model.offer {
                ErrorLine(text: message)
                HStack {
                    Spacer()
                    Button("Cancel", role: .cancel) { model.closePlans() }.keyboardShortcut(.cancelAction)
                    // Refused as too old: trying again gets the same answer; updating is what helps.
                    if CloudAccountModel.asksForUpdate(message), let update = model.updateApp {
                        Button(HomePresentation.updateActionTitle) { model.closePlans(); update() }.buttonStyle(.airProminent).keyboardShortcut(.defaultAction)
                    } else {
                        Button("Try Again") { model.loadOffer() }.buttonStyle(.airProminent).keyboardShortcut(.defaultAction)
                    }
                }
            } else {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Loading plans…").foregroundStyle(Air.quiet)
                }
                HStack { Spacer(); Button("Cancel", role: .cancel) { model.closePlans() }.keyboardShortcut(.cancelAction) }
            }
        }
    }

    @ViewBuilder private func cards(_ offer: ParaAirCloudBillingOffer) -> some View {
        let priced = offer.unitAmountCents(plan, interval) != nil
        HStack(spacing: Air.Space.md) {
            AirSegmented("Billing period", selection: $interval,
                         options: [(ParaAirCloudBilling.Interval.month, "Monthly"), (.year, "Yearly")])
            // Said once, beside the switch, so a card only ever shows the price of the period chosen.
            if let saving = Self.yearlySaving(offer) { Text(saving).foregroundStyle(Air.quiet) }
        }
        HStack(alignment: .top, spacing: Air.Space.lg) {
            PlanCard(option: choice.personal,
                     offer: CloudPlanOffer.card(.personal, interval: interval, seats: 1, available: choice.personal.available, offer: offer),
                     selected: plan == .personal) {
                plan = .personal; planChosen = true
            } footer: {
                EmptyView()
            }
            PlanCard(option: choice.team,
                     offer: CloudPlanOffer.card(.team, interval: interval, seats: seats, available: choice.team.available, offer: offer),
                     selected: plan == .team) {
                plan = .team; planChosen = true
            } footer: {
                Stepper(value: Binding(get: { seats }, set: { seats = $0; seatsChosen = true }), in: 1...ParaAirCloudBillingCatalog.maxSeats) {
                    Text(seats == 1 ? "1 seat" : "\(seats) seats").monospacedDigit()
                }
                .accessibilityLabel("Team seats")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        if plan == .team, let target {
            HStack(spacing: Air.Space.md) {
                if choice.team.workspaces.count > 1 {
                    AirMenuPicker("Team workspace", selection: $teamWorkspaceID,
                                  value: choice.team.workspaces.first { $0.id == teamWorkspaceID }?.name ?? target.name) {
                        ForEach(choice.team.workspaces) { Text($0.name).tag(Optional($0.id)) }
                    }
                    .frame(maxWidth: 300, alignment: .leading)
                }
                Text("Choose at least one seat for each member of \(target.name).")
                    .font(.callout).foregroundStyle(Air.quiet).fixedSize(horizontal: false, vertical: true)
            }
        }
        HStack(spacing: 10) {
            Text("\(offer.currency == "USD" ? "US dollars" : offer.currency), before tax. \(Self.seller(offer))")
                .font(.callout).foregroundStyle(Air.quiet)
            Spacer(minLength: Air.Space.md)
            Button("Cancel", role: .cancel) { model.closePlans() }
                .keyboardShortcut(.cancelAction)
            Button("Continue") {
                agrees = false; showsFullTerms = false
                // Fresh terms each time: the renewal date in them is the day of the checkout.
                model.loadQuote(selection, force: true)
                step = .review
            }
            .buttonStyle(.airProminent)
            .keyboardShortcut(.defaultAction)
            .disabled(target == nil || !priced)
        }
        .controlSize(.large)
    }

    /// "Save up to 17% yearly", from the offer's own prices; nil when no plan is sold both ways for less by the year.
    static func yearlySaving(_ offer: ParaAirCloudBillingOffer) -> String? {
        let shares = [ParaAirCloudBilling.Plan.personal, .team].compactMap { plan -> Double? in
            guard let saving = offer.yearlySavingsCents(plan), saving > 0, let month = offer.unitAmountCents(plan, .month), month > 0 else { return nil }
            return Double(saving) / Double(month * 12)
        }
        // Rounded down: never more than a plan really saves.
        guard let best = shares.max().map({ Int($0 * 100) }), best > 0 else { return nil }
        return Set(shares.map { Int($0 * 100) }).count > 1 ? "Save up to \(best)% yearly" : "Save \(best)% yearly"
    }

    // MARK: Review

    @ViewBuilder private func review(_ workspace: ParaAirCloudMe.Workspace) -> some View {
        let shown: CloudAccountModel.Quote? = {
            if case .loaded(let quote) = model.quote, quote.selection == selection { return quote }
            return nil
        }()
        let trial = shown?.offer.quote?.trialDays
        // With a trial the first charge waits for its end; the box below says the same in the service's words.
        let firstCharge = trial == nil ? nil : shown?.offer.quote?.firstChargeAt.map { "First charge on \(CloudBillingPresentation.formatDeadline($0))." }
        let detail = [plan == .team ? "For \(workspace.name)." : "For your personal workspace.",
                      (shown?.offer ?? loadedOffer).map(Self.seller), firstCharge].compactMap { $0 }.joined(separator: " ")
        header(trial.map { "Start your \($0)-day free trial" } ?? "Review and continue", detail)
        if let shown {
            terms(shown.terms)
        } else if case .failed(let failed, let message) = model.quote, failed == selection {
            ErrorLine(text: message)
        } else {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Loading the plan terms…").foregroundStyle(Air.quiet)
            }
        }
        if case .failed(let message) = model.checkout { ErrorLine(text: message) }
        // Refused as too old, for the terms or the checkout: trying again or paying gets the same answer; updating is
        // what helps (the floor can go up after the plans loaded).
        let update: (@MainActor () -> Void)? = {
            if case .failed(let failed, let message) = model.quote, failed == selection, CloudAccountModel.asksForUpdate(message) { return model.updateApp }
            if case .failed(let message) = model.checkout, CloudAccountModel.asksForUpdate(message) { return model.updateApp }
            return nil
        }()
        HStack(spacing: 10) {
            Button("Back") { step = .choose }.disabled(working)
            Spacer()
            if working { ProgressView().controlSize(.small).accessibilityLabel("Opening the payment page") }
            if update == nil, case .failed(let failed, _) = model.quote, failed == selection {
                Button("Try Again") { model.loadQuote(selection, force: true) }
            }
            Button("Cancel", role: .cancel) { model.closePlans() }
                .keyboardShortcut(.cancelAction)
            if let update {
                Button(HomePresentation.updateActionTitle) { model.closePlans(); update() }
                    .buttonStyle(.airProminent)
                    .keyboardShortcut(.defaultAction)
            } else {
                payButton(workspace: workspace, shown: shown, trial: trial)
            }
        }
    }

    /// Continue to Payment (Start Free Trial with a trial): the checkout for the terms on screen, once the box is ticked.
    @ViewBuilder private func payButton(workspace: ParaAirCloudMe.Workspace, shown: CloudAccountModel.Quote?, trial: Int?) -> some View {
        Button(trial == nil ? "Continue to Payment" : "Start Free Trial") {
            guard let shown else { return }
            // The one box covers both consents the record keeps.
            model.startCheckout(ParaAirCloudCheckoutRequest(
                workspaceID: workspace.id, plan: plan, interval: interval, seats: selection.seats,
                consent: ParaAirCloudCheckoutConsent(disclosureVersion: shown.offer.disclosureVersion, autoRenew: agrees, terms: agrees),
                trialDays: shown.offer.quote?.trialDays ?? 0))
        }
        .buttonStyle(.airProminent)
        .keyboardShortcut(.defaultAction)
        .disabled(shown == nil || !agrees || working || model.pendingCheckout != nil)
    }

    /// The service's short summary, its full box (Appendix A) one click away, and its consent sentences beside one
    /// unticked box. Stripe's page then shows the price, trial and dates again with the card form.
    @ViewBuilder private func terms(_ terms: ParaAirCloudCheckoutTerms) -> some View {
        if terms.summary.isEmpty {
            fullTerms(terms)
        } else {
            VStack(alignment: .leading, spacing: Air.Space.md) {
                ForEach(Array(terms.summary.enumerated()), id: \.offset) { index, line in
                    Text(line)
                        .font(index == 0 ? .title3.weight(.semibold) : .body)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
            DisclosureGroup(isExpanded: $showsFullTerms) { fullTerms(terms).padding(.top, 6) } label: { Text("Show full terms") }
        }
        // The native checkbox: its box and its sentence both tick it, and the sentence's links still open. The box takes
        // the sage; the links stay ink.
        Toggle(isOn: $agrees) {
            Text(Self.consentText(terms.consent)).fixedSize(horizontal: false, vertical: true).tint(Air.ink)
        }
            .toggleStyle(.checkbox)
            .tint(Air.accent)
            .disabled(working)
    }

    /// The service's whole box: heading, price line and bullets.
    @ViewBuilder private func fullTerms(_ terms: ParaAirCloudCheckoutTerms) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(terms.heading).font(.headline)
            Text(terms.priceLine).fontWeight(.medium)
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(terms.bullets.enumerated()), id: \.offset) { _, bullet in
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text("•").foregroundStyle(Air.quiet).accessibilityHidden(true)
                        Text(bullet).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AirSurface(radius: Air.Radius.inset))
        .accessibilityElement(children: .combine)
    }

    /// Consent text with its Markdown links. Only https links stay links; any other target shows as plain text.
    static func consentText(_ markdown: String) -> AttributedString {
        guard var text = try? AttributedString(markdown: markdown, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) else {
            return AttributedString(markdown)
        }
        let unsafe = text.runs.compactMap { run in run.link.map { $0.scheme?.lowercased() == "https" ? nil : run.range } ?? nil }
        for range in unsafe { text[range].link = nil }
        // Links read as the app's other links: ink, underlined (the Toggle's tint sets the ink).
        let links = text.runs.compactMap { run in run.link == nil ? nil : run.range }
        for range in links { text[range].underlineStyle = .single }
        return text
    }

    // MARK: Paying in the browser

    /// Waiting for the processor's webhook, then the plan as `/v1/me` reports it. When the wait runs out the sheet
    /// turns neutral: the payment may still arrive, and Check Again looks once more.
    @ViewBuilder private var opened: some View {
        let workspace = model.summary?.workspaces.first { $0.id == model.checkoutWorkspaceID }
        let billing = workspace?.billing
        let paid = (billing?.status == .active || billing?.status == .pastDue) && billing?.checkoutAvailable == false
        if let billing, paid {
            header(billing.inTrial ? "Your free trial has started"
                   : "Your \(billing.plan.map { $0 == .team ? "Team " : "Personal " } ?? "")plan is active", nil)
            // The plan size leads, as on the plan cards; it comes from /v1/me, so it is what the service now grants.
            VStack(alignment: .leading, spacing: 4) {
                if let limit = workspace?.plan?.storageLimitBytes, limit > 0 {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(CloudUsagePresentation.format(limit)).airDisplay(Air.Size.figure).monospacedDigit()
                        Text("of storage").font(.callout).foregroundStyle(Air.quiet)
                    }
                }
                let period = billing.interval == .year ? "Billed yearly" : billing.interval == .month ? "Billed monthly" : nil
                let lines = billing.inTrial
                    ? [billing.trialEndsAt.map { "Free trial until \(CloudBillingPresentation.formatDeadline($0))." }, period.map { $0 + " after that." }]
                    : [period.map { $0 + "." }, billing.currentPeriodEnd.map { "Renews \(CloudBillingPresentation.formatDeadline($0))." }]
                Text(lines.compactMap { $0 }.joined(separator: " "))
                    .foregroundStyle(Air.quiet)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
        } else if model.paymentWaitTimedOut {
            header("Waiting for your payment", nil)
            Text("ParaAir hasn’t seen this payment yet. If you paid, your plan shows here once the payment goes through, which can take a few minutes. "
                 + "If you closed the page without paying, open it again or start over.")
                .fixedSize(horizontal: false, vertical: true)
        } else {
            header("Finish in your browser", nil)
            Text((model.pendingCheckout?.trialDays ?? 0) > 0
                 ? "Add your payment method on the page that opened. Nothing is charged until your free trial ends. ParaAir shows the trial as soon as it starts."
                 : "Complete the payment on the page that opened. ParaAir updates your plan when the payment goes through.")
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text((model.pendingCheckout?.trialDays ?? 0) > 0 ? "Waiting for your trial to start…" : "Waiting for the payment to go through…")
                    .foregroundStyle(Air.quiet)
            }
            .accessibilityElement(children: .combine)
        }
        HStack(spacing: 10) {
            if !paid {
                if model.paymentWaitTimedOut { AirButton("Check Again", label: "Check", action: model.checkPaymentAgain) }
                Button("Reopen Page", action: model.reopenCheckout)
                Button("Start Over") { confirmingStartOver = true }
            }
            Spacer()
            Button("Done") { model.closePlans() }
                .buttonStyle(.airProminent)
                .keyboardShortcut(.defaultAction)
        }
        .controlSize(.large)
    }
}

/// One plan as a selectable card: its name, one price for the period chosen, what it holds, then the seat stepper or why
/// it can't be chosen. Rows sit on the same lines in both cards.
private struct PlanCard<Footer: View>: View {
    let option: CloudPlanChoice.Option
    let offer: CloudPlanOffer
    let selected: Bool
    let select: () -> Void
    @ViewBuilder let footer: () -> Footer

    /// "1 TB of storage for you", "3 TB shared by the team": the seats are on the stepper below.
    private var holds: String {
        let seats = offer.sizeCaption.range(of: ", shared by the team")
        return offer.sizeCaption.hasPrefix("per seat") || seats == nil ? "\(offer.size) \(offer.sizeCaption)" : "\(offer.size) shared by the team"
    }

    var body: some View {
        let chosen = selected && option.available
        // "$10 per month" as a figure and its unit; words such as "Not available yet" stay words.
        let price = offer.price.range(of: " per ").map { (figure: String(offer.price[..<$0.lowerBound]), unit: String(offer.price[$0.lowerBound...])) }
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(offer.name).font(.headline)
                Spacer(minLength: Air.Space.sm)
                Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(chosen ? AnyShapeStyle(Air.accent) : AnyShapeStyle(.tertiary))
                    .accessibilityHidden(true)
            }
            HStack(alignment: .firstTextBaseline, spacing: Air.Space.xs) {
                if let price {
                    Text(price.figure).font(.airFigure)
                    Text(price.unit.trimmingCharacters(in: .whitespaces)).foregroundStyle(Air.quiet)
                } else {
                    Text(offer.price).font(.title3)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            .frame(height: 40, alignment: .bottomLeading)
            .padding(.top, Air.Space.md)
            VStack(alignment: .leading, spacing: 6) {
                Text(holds)
                // The other period's price belongs to the switch above, not to this card, and one seat's price is the price.
                if option.reason == nil, !offer.detail.hasPrefix("Or "), offer.detail != "\(price?.figure ?? "") per seat" { Text(offer.detail) }
            }
            .foregroundStyle(Air.quiet)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, Air.Space.lg)
            Spacer(minLength: Air.Space.lg)
            if let reason = option.reason {
                Text(reason).font(.callout).foregroundStyle(Air.quiet).fixedSize(horizontal: false, vertical: true)
            } else {
                footer()
            }
        }
        .opacity(option.available ? 1 : 0.6)
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: 190, maxHeight: .infinity, alignment: .topLeading)
        .background(AirSurface())
        .overlay(RoundedRectangle(cornerRadius: Air.Radius.sheet, style: .continuous)
            .strokeBorder(Air.accent, lineWidth: 2).opacity(chosen ? 1 : 0))
        .airAnimation(AirMotion.hover, value: chosen)
        .contentShape(RoundedRectangle(cornerRadius: Air.Radius.sheet, style: .continuous))
        .onTapGesture { if option.available { select() } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(offer.name), \(offer.size), \(offer.price)")
        .accessibilityAddTraits(selected && option.available ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { if option.available { select() } }
    }
}
