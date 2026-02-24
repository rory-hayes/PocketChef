import SwiftUI
import SwiftData

struct RootView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase

    @Query private var pantryItems: [PantryItem]
    @Query private var settings: [AppSettings]
    @Query private var goals: [MacroGoal]
    @Query(sort: [SortDescriptor(\FoodIntakeLog.consumedAt, order: .reverse)])
    private var foodLogs: [FoodIntakeLog]
    @AppStorage("hasSeenFirstRunSplash") private var hasSeenFirstRunSplash = false
    @State private var isPresentingFirstRunSplash = false
    @State private var hasScheduledSplashCheck = false

    var body: some View {
        ZStack {
            Group {
                if let settings = settings.first, settings.hasCompletedOnboarding {
                    MainTabView(
                        pantryItems: pantryItems,
                        settings: settings,
                        goal: goals.first ?? MacroGoal()
                    )
                } else {
                    OnboardingView()
                }
            }

            if isPresentingFirstRunSplash {
                FirstRunSplashView()
                    .transition(.opacity.combined(with: .scale(scale: 1.02)))
            }
        }
        .task {
            viewModel.bootstrap(modelContext: modelContext, pantryItems: pantryItems, settings: settings)
            scheduleFirstRunSplashIfNeeded()
            if let settings = settings.first {
                await viewModel.refreshSubscriptionEntitlement(settings: settings)
            }
            await viewModel.refreshNotificationAuthorizationStatus()
            await syncNotificationsIfPossible()
        }
        .onAppear(perform: scheduleFirstRunSplashIfNeeded)
        .onChange(of: settings.count) { _, _ in
            scheduleFirstRunSplashIfNeeded()
            Task {
                if let settings = settings.first {
                    await viewModel.refreshSubscriptionEntitlement(settings: settings)
                }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active || phase == .background else { return }
            Task {
                if let settings = settings.first {
                    await viewModel.refreshSubscriptionEntitlement(settings: settings)
                }
                await viewModel.refreshNotificationAuthorizationStatus()
                await syncNotificationsIfPossible()
            }
        }
        .onChange(of: notificationSyncSignature) { _, _ in
            Task {
                await syncNotificationsIfPossible()
            }
        }
        .alert("PocketChef", isPresented: Binding(
            get: { viewModel.errorMessage != nil },
            set: { show in
                if !show { viewModel.clearError() }
            }
        )) {
            Button("OK", role: .cancel) {
                viewModel.clearError()
            }
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
        .sheet(item: $viewModel.paywallContext) { context in
            if let settings = settings.first {
                ProPaywallView(context: context, settings: settings)
                    .environmentObject(viewModel)
            } else {
                ContentUnavailableView("Paywall Unavailable", systemImage: "crown", description: Text("Please reopen PocketChef and try again."))
                    .presentationDetents([.medium])
            }
        }
    }

    private func scheduleFirstRunSplashIfNeeded() {
        guard !hasScheduledSplashCheck else { return }
        guard !ProcessInfo.processInfo.arguments.contains("--uitest-skip-first-run-splash") else {
            hasScheduledSplashCheck = true
            return
        }
        guard !hasSeenFirstRunSplash else {
            hasScheduledSplashCheck = true
            return
        }
        guard let settings = settings.first, !settings.hasCompletedOnboarding else { return }

        hasScheduledSplashCheck = true
        isPresentingFirstRunSplash = true

        Task {
            try? await Task.sleep(for: .seconds(1.2))
            withAnimation(.easeOut(duration: 0.25)) {
                isPresentingFirstRunSplash = false
            }
            hasSeenFirstRunSplash = true
        }
    }

    private var notificationSyncSignature: String {
        let goalSignature: String
        if let goal = goals.first {
            goalSignature = "\(goal.proteinG)-\(goal.carbsG)-\(goal.fatG)-\(goal.calories)-\(goal.tolerancePercent)"
        } else {
            goalSignature = "no-goal"
        }

        let settingsSignature: String
        if let settings = settings.first {
            settingsSignature = [
                settings.hasCompletedOnboarding ? "1" : "0",
                settings.notificationsEnabled ? "1" : "0",
                settings.notifyUseSoon ? "1" : "0",
                settings.notifyNextMeal ? "1" : "0",
                settings.notifyMacroGap ? "1" : "0",
                settings.notifyShoppingFinish ? "1" : "0",
                "\(settings.notificationQuietHoursStartHour)",
                "\(settings.notificationQuietHoursEndHour)",
                "\(settings.notificationDailyCap)",
                "\(settings.notificationNextMealLeadMinutes)"
            ].joined(separator: "|")
        } else {
            settingsSignature = "no-settings"
        }

        let pantrySignature = pantryItems
            .sorted { $0.id.uuidString < $1.id.uuidString }
            .map { "\($0.id.uuidString)-\($0.quantityBaseUnit)-\($0.wasteStatus)-\($0.updatedAt.timeIntervalSince1970)" }
            .joined(separator: ",")

        let foodLogSignature = foodLogs
            .prefix(40)
            .map { "\($0.id.uuidString)-\($0.updatedAt.timeIntervalSince1970)" }
            .joined(separator: ",")

        let planSignature: String
        if let week = viewModel.weeklyPlan {
            let mealSignature = week.days
                .flatMap(\.meals)
                .map { "\($0.id.uuidString)-\($0.recipe.id)-\($0.servingMultiplier)" }
                .joined(separator: ",")
            planSignature = "\(week.weekStartDate.timeIntervalSince1970)-\(mealSignature)"
        } else {
            planSignature = "no-weekly-plan"
        }

        let stagedSignature = viewModel.stagedShoppingSelections.sorted().joined(separator: ",")
        let tabSignature = String(describing: viewModel.selectedTab)

        return [goalSignature, settingsSignature, pantrySignature, foodLogSignature, planSignature, stagedSignature, tabSignature]
            .joined(separator: "#")
    }

    private func syncNotificationsIfPossible() async {
        guard let settings = settings.first,
              settings.hasCompletedOnboarding,
              let goal = goals.first else {
            await viewModel.cancelManagedNotifications()
            return
        }

        let todayLogs = foodLogs.filter { Calendar.current.isDateInToday($0.consumedAt) }
        let state = NotificationEvaluationState(
            now: .now,
            goal: goal,
            settings: settings,
            pantryItems: pantryItems,
            weeklyPlan: viewModel.weeklyPlan,
            todayFoodLogs: todayLogs,
            stagedShoppingKeys: viewModel.stagedShoppingSelections,
            selectedTab: viewModel.selectedTab,
            isForeground: scenePhase == .active
        )

        await viewModel.syncNotificationSchedules(state: state)
    }
}

private struct FirstRunSplashView: View {
    var body: some View {
        ZStack {
            PocketChefBackground()
            VStack(spacing: 12) {
                Image(systemName: "fork.knife.circle.fill")
                    .font(.system(size: 72))
                    .foregroundStyle(PocketChefPalette.primary)
                Text("PocketChef")
                    .font(.system(size: 36, weight: .bold, design: .rounded))
                    .foregroundStyle(PocketChefPalette.primary)
                Text("Waste less food. Hit your macros.")
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(.primary)
            }
            .padding(28)
            .background(PocketChefPalette.cardFill)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .shadow(color: .black.opacity(0.12), radius: 20, x: 0, y: 10)
            .padding(PocketChefLayout.screenHorizontalPadding)
        }
        .ignoresSafeArea()
    }
}

private struct MainTabView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @Environment(\.modelContext) private var modelContext

    let pantryItems: [PantryItem]
    let settings: AppSettings
    let goal: MacroGoal

    var body: some View {
        TabView(selection: $viewModel.selectedTab) {
            HomeView(pantryItems: pantryItems, goal: goal, settings: settings)
                .tabItem {
                    Label("Home", systemImage: "house")
                }
                .tag(AppTab.home)

            PantryView(settings: settings)
                .tabItem {
                    Label("Pantry", systemImage: "cabinet")
                }
                .tag(AppTab.pantry)

            RecipesView(goal: goal, settings: settings, pantryItems: pantryItems)
                .tabItem {
                    Label("Recipes", systemImage: "fork.knife")
                }
                .tag(AppTab.recipes)

            PlannerView(goal: goal, settings: settings, pantryItems: pantryItems)
                .tabItem {
                    Label("Planner", systemImage: "calendar")
                }
                .tag(AppTab.planner)

            ShoppingView(settings: settings, pantryItems: pantryItems)
                .tabItem {
                    Label("Shopping", systemImage: "cart")
                }
                .tag(AppTab.shopping)

            InsightsView(goal: goal)
                .tabItem {
                    Label("Insights", systemImage: "chart.bar")
                }
                .tag(AppTab.insights)

            AppSettingsView()
                .tabItem {
                    Label("Settings", systemImage: "gearshape")
                }
                .tag(AppTab.settings)

            SavedMealsLibraryView(screenTitle: "My Meals", showDoneButton: false)
                .tabItem {
                    Label("My Meals", systemImage: "fork.knife.circle")
                }
                .tag(AppTab.myMeals)
        }
        .tint(PocketChefPalette.primary)
        .toolbarBackground(PocketChefPalette.tabBarBackground, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
        .toolbarColorScheme(.light, for: .tabBar)
        .onAppear {
            viewModel.refreshShoppingList(pantryItems: pantryItems, settings: settings)
            applyPendingNotificationRouteIfNeeded()
        }
        .onChange(of: pantryItems.count) { _, _ in
            viewModel.refreshShoppingList(pantryItems: pantryItems, settings: settings)
        }
        .onChange(of: viewModel.weeklyPlan) { _, _ in
            viewModel.refreshShoppingList(pantryItems: pantryItems, settings: settings)
        }
        .onChange(of: settings.unitPreference) { _, _ in
            viewModel.refreshShoppingList(pantryItems: pantryItems, settings: settings)
        }
        .onDisappear {
            try? modelContext.save()
        }
        .onChange(of: viewModel.pendingNotificationRoute) { _, _ in
            applyPendingNotificationRouteIfNeeded()
        }
    }

    private func applyPendingNotificationRouteIfNeeded() {
        guard let payload = viewModel.consumeNotificationRoute() else { return }
        viewModel.applyNotificationRoute(payload)
    }
}

enum PocketChefPalette {
    static let primary = Color(hex: "2E8B57")
    static let secondary = Color(hex: "F2994A")
    static let accent = Color(hex: "1F9D9A")
    static let canvasTop = Color(hex: "FFF2DB")
    static let canvasBottom = Color(hex: "EAF7EE")
    static let cardFill = Color.white.opacity(0.86)
    static let cardBorder = Color.white.opacity(0.72)
    static let tabBarBackground = Color(hex: "F8F2E8")
}

enum PocketChefLayout {
    static let screenHorizontalPadding: CGFloat = 16
}

struct PocketChefBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [PocketChefPalette.canvasTop, PocketChefPalette.canvasBottom],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Circle()
                .fill(
                    LinearGradient(
                        colors: [PocketChefPalette.secondary.opacity(0.35), .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 320, height: 320)
                .offset(x: -120, y: -270)
                .blur(radius: 6)

            Circle()
                .fill(
                    LinearGradient(
                        colors: [PocketChefPalette.accent.opacity(0.26), .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 340, height: 340)
                .offset(x: 130, y: 260)
                .blur(radius: 8)
        }
        .ignoresSafeArea()
    }
}

struct PocketChefCard<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(PocketChefPalette.cardFill)
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .stroke(PocketChefPalette.cardBorder, lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.09), radius: 15, x: 0, y: 7)
            )
    }
}

struct PocketChefChip: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(color.opacity(0.14))
            .clipShape(Capsule())
    }
}

struct PocketChefPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline.weight(.semibold))
            .padding(.vertical, 12)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
            .foregroundStyle(.white)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [PocketChefPalette.primary, PocketChefPalette.accent],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            )
            .opacity(configuration.isPressed ? 0.85 : 1)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct PocketChefSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .padding(.vertical, 10)
            .padding(.horizontal, 14)
            .foregroundStyle(PocketChefPalette.primary)
            .background(PocketChefPalette.primary.opacity(0.12))
            .clipShape(Capsule())
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

extension Color {
    init(hex: String) {
        let clean = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: clean).scanHexInt64(&int)
        let red, green, blue: UInt64

        switch clean.count {
        case 6:
            red = (int >> 16) & 0xff
            green = (int >> 8) & 0xff
            blue = int & 0xff
        default:
            red = 1
            green = 1
            blue = 1
        }

        self.init(
            .sRGB,
            red: Double(red) / 255,
            green: Double(green) / 255,
            blue: Double(blue) / 255,
            opacity: 1
        )
    }
}
