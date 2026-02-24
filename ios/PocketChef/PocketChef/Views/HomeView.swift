import SwiftUI
import SwiftData
import PhotosUI
import UIKit

struct HomeView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @Environment(\.modelContext) private var modelContext

    @Query(sort: [SortDescriptor(\FoodIntakeLog.consumedAt, order: .reverse)])
    private var foodLogs: [FoodIntakeLog]
    @Query(sort: [SortDescriptor(\UserSavedMeal.updatedAt, order: .reverse)])
    private var savedMeals: [UserSavedMeal]

    let pantryItems: [PantryItem]
    let goal: MacroGoal
    let settings: AppSettings

    @State private var foodEntryText = ""
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var selectedFoodPhotoData: Data?
    @State private var showingCameraCapture = false
    @State private var showingPhotoSourceDialog = false
    @State private var showingPhotoLibraryPicker = false
    @State private var menuTextInput = ""
    @State private var selectedMenuPhotoItem: PhotosPickerItem?
    @State private var selectedMenuPhotoData: Data?
    @State private var showingMenuCameraCapture = false
    @State private var showingMenuPhotoSourceDialog = false
    @State private var showingMenuPhotoLibraryPicker = false
    @State private var menuRecommendation: MenuRecommendResponse?
    @State private var showingSavedMealsLibrary = false
    @State private var editingFoodLog: FoodIntakeLog?
    @State private var cookNowRecipe: Recipe?
    @State private var isPreparingCookNowRecipe = false
    @FocusState private var isFoodEntryFocused: Bool

    var body: some View {
        NavigationStack {
            ZStack {
                PocketChefBackground()

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        introCard

                        MacroProgressCard(
                            total: consumedTodayMacroTotal,
                            planned: plannedTodayMacroTotal,
                            logged: loggedTodayMacroTotal,
                            goal: goal
                        )

                        if todayPlan == nil {
                            PocketChefCard {
                                Text("No weekly plan for today yet. You can still log eaten food below and track progress.")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        foodLoggingCard

                        PocketChefCard {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Next Meal")
                                    .font(.title3.weight(.bold))
                                    .fontDesign(.rounded)

                                if let nextMeal {
                                    NavigationLink {
                                        RecipeDetailView(
                                            recipe: nextMeal.recipe,
                                            goal: goal,
                                            settings: settings,
                                            pantryItems: pantryItems,
                                            initialMultiplier: nextMeal.servingMultiplier
                                        )
                                    } label: {
                                        HStack(alignment: .top, spacing: 12) {
                                            VStack(alignment: .leading, spacing: 6) {
                                                PocketChefChip(text: nextMeal.slot.title, color: PocketChefPalette.accent)

                                                Text(nextMeal.recipe.title)
                                                    .font(.headline.weight(.semibold))
                                                    .fontDesign(.rounded)
                                                Text("Servings: \(UnitConverter.format(nextMeal.servingMultiplier))x")
                                                    .font(.subheadline)
                                                    .foregroundStyle(.secondary)
                                            }

                                            Spacer(minLength: 0)

                                            Image(systemName: "chevron.right")
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(.secondary)
                                                .padding(.top, 4)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(12)
                                        .background(.white.opacity(0.52))
                                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("nextMealCardLink")
                                } else {
                                    Text("No upcoming meal scheduled.")
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }

                        PocketChefCard {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Use Soon")
                                    .font(.title3.weight(.bold))
                                    .fontDesign(.rounded)

                                if urgentItems.isEmpty {
                                    Text("Your pantry items are in a safe freshness window.")
                                        .foregroundStyle(.secondary)
                                } else {
                                    ForEach(urgentItems, id: \.id) { item in
                                        HStack(alignment: .top, spacing: 10) {
                                            VStack(alignment: .leading, spacing: 5) {
                                                Text(item.name)
                                                    .font(.headline.weight(.semibold))
                                                    .fontDesign(.rounded)
                                                Text("Urgency: \(Int(item.urgencyScore * 100))%")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                            Spacer()
                                            Text(
                                                UnitConverter.fromBaseUnit(
                                                    quantity: item.quantityBaseUnit,
                                                    baseUnit: item.baseUnit,
                                                    preference: item.displayUnitPreferenceEnum
                                                )
                                            )
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(PocketChefPalette.primary)
                                        }
                                        .padding(12)
                                        .background(.white.opacity(0.52))
                                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    }

                                    Button {
                                        Task {
                                            await prepareCookNowRecipe()
                                        }
                                    } label: {
                                        if isPreparingCookNowRecipe {
                                            HStack(spacing: 8) {
                                                ProgressView()
                                                    .tint(.white)
                                                Text("Finding recipe...")
                                            }
                                        } else {
                                            Label("Cook Now", systemImage: "flame.fill")
                                        }
                                    }
                                    .buttonStyle(PocketChefPrimaryButtonStyle())
                                    .disabled(isPreparingCookNowRecipe)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, PocketChefLayout.screenHorizontalPadding)
                    .padding(.top, 10)
                    .padding(.bottom, 30)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle("Today")
            .toolbarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        isFoodEntryFocused = false
                    }
                }
            }
            .onChange(of: selectedPhotoItem) { _, newValue in
                guard let newValue else { return }
                Task {
                    if let data = try? await newValue.loadTransferable(type: Data.self) {
                        selectedFoodPhotoData = data
                    }
                }
            }
            .onChange(of: selectedMenuPhotoItem) { _, newValue in
                guard let newValue else { return }
                Task {
                    if let data = try? await newValue.loadTransferable(type: Data.self) {
                        selectedMenuPhotoData = data
                    }
                }
            }
            .photosPicker(isPresented: $showingPhotoLibraryPicker, selection: $selectedPhotoItem, matching: .images)
            .photosPicker(isPresented: $showingMenuPhotoLibraryPicker, selection: $selectedMenuPhotoItem, matching: .images)
            .fullScreenCover(isPresented: $showingCameraCapture) {
                CameraCapturePicker(capturedPhotoData: $selectedFoodPhotoData)
            }
            .fullScreenCover(isPresented: $showingMenuCameraCapture) {
                CameraCapturePicker(capturedPhotoData: $selectedMenuPhotoData)
            }
            .sheet(isPresented: $showingSavedMealsLibrary) {
                SavedMealsLibraryView()
                    .environmentObject(viewModel)
            }
            .sheet(item: $editingFoodLog) { log in
                FoodIntakeLogEditorSheet(log: log)
                    .environmentObject(viewModel)
            }
            .navigationDestination(item: $cookNowRecipe) { recipe in
                RecipeDetailView(
                    recipe: recipe,
                    goal: goal,
                    settings: settings,
                    pantryItems: pantryItems
                )
                .environmentObject(viewModel)
            }
            .onAppear {
                if let routeRecipe = viewModel.consumePendingHomeRecipeNavigation() {
                    cookNowRecipe = routeRecipe
                }
            }
            .onChange(of: viewModel.pendingHomeRecipeNavigation) { _, _ in
                if let routeRecipe = viewModel.consumePendingHomeRecipeNavigation() {
                    cookNowRecipe = routeRecipe
                }
            }
        }
    }

    private var introCard: some View {
        PocketChefCard {
            VStack(alignment: .leading, spacing: 10) {
                Text("PocketChef")
                    .font(.system(size: 31, weight: .bold, design: .rounded))
                    .foregroundStyle(PocketChefPalette.primary)

                Text("Waste less food. Hit your macros.")
                    .font(.title3.weight(.semibold))
                    .fontDesign(.rounded)

                Text("Your virtual kitchen and meal planner are synced for today's decisions.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        PocketChefChip(
                            text: "\(pantryItems.filter { $0.wasteStatusEnum == .active }.count) active pantry items",
                            color: PocketChefPalette.primary
                        )
                        PocketChefChip(text: "Tolerance ±\(goal.tolerancePercent)%", color: PocketChefPalette.secondary)
                        PocketChefChip(
                            text: viewModel.isUsingLiveAPI ? "AI live" : "AI fallback",
                            color: viewModel.isUsingLiveAPI ? PocketChefPalette.accent : PocketChefPalette.secondary
                        )
                    }
                }
            }
        }
    }

    private var foodLoggingCard: some View {
        PocketChefCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("Log What You Ate")
                    .font(.title3.weight(.bold))
                    .fontDesign(.rounded)

                Text("Describe your meal in free text, optionally add a photo, and PocketChef will estimate macros and add them to today's progress.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                TextField("Example: grilled chicken bowl with rice and avocado", text: $foodEntryText, axis: .vertical)
                    .lineLimit(2...4)
                    .textFieldStyle(.roundedBorder)
                    .focused($isFoodEntryFocused)

                HStack(spacing: 8) {
                    Button {
                        showingPhotoSourceDialog = true
                    } label: {
                        Label("Take Photo", systemImage: "camera")
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                    .buttonStyle(PocketChefSecondaryButtonStyle())
                    .popover(
                        isPresented: $showingPhotoSourceDialog,
                        attachmentAnchor: .rect(.bounds),
                        arrowEdge: .top
                    ) {
                        photoSourcePopover
                            .presentationCompactAdaptation(.popover)
                    }

                    Button {
                        showingSavedMealsLibrary = true
                    } label: {
                        Label("Add Meal", systemImage: "fork.knife.circle")
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                    .buttonStyle(PocketChefSecondaryButtonStyle())
                }
                .frame(maxWidth: .infinity)

                if selectedFoodPhotoData != nil {
                    HStack {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Text("Photo attached")
                            .font(.caption.weight(.semibold))
                        Spacer()
                        Button("Remove") {
                            selectedPhotoItem = nil
                            selectedFoodPhotoData = nil
                        }
                        .font(.caption)
                    }
                }

                Button {
                    Task {
                        await viewModel.estimateAndLogFoodIntake(
                            description: foodEntryText,
                            imageData: selectedFoodPhotoData,
                            modelContext: modelContext,
                            settings: settings
                        )
                        foodEntryText = ""
                        selectedPhotoItem = nil
                        selectedFoodPhotoData = nil
                    }
                } label: {
                    if viewModel.isBusy {
                        HStack {
                            ProgressView()
                                .tint(.white)
                            Text("Estimating...")
                        }
                    } else {
                        Text("Estimate & Add")
                    }
                }
                .buttonStyle(PocketChefPrimaryButtonStyle())
                .disabled(
                    (foodEntryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && selectedFoodPhotoData == nil)
                    || viewModel.isBusy
                )

                Divider()

                Text("Restaurant Menu Coach")
                    .font(.headline.weight(.semibold))
                    .fontDesign(.rounded)

                Text("Upload or snap a menu photo and PocketChef will suggest the best meal based on your remaining targets today.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                TextField("Optional menu text (specials, section, etc.)", text: $menuTextInput, axis: .vertical)
                    .lineLimit(2...5)
                    .textFieldStyle(.roundedBorder)

                HStack(spacing: 8) {
                    Button {
                        showingMenuPhotoSourceDialog = true
                    } label: {
                        Label("Menu Photo", systemImage: "menucard.fill")
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                    .buttonStyle(PocketChefSecondaryButtonStyle())
                    .popover(
                        isPresented: $showingMenuPhotoSourceDialog,
                        attachmentAnchor: .rect(.bounds),
                        arrowEdge: .top
                    ) {
                        menuPhotoSourcePopover
                            .presentationCompactAdaptation(.popover)
                    }
                }
                .frame(maxWidth: .infinity)

                if selectedMenuPhotoData != nil {
                    HStack {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Text("Menu photo attached")
                            .font(.caption.weight(.semibold))
                        Spacer()
                        Button("Remove") {
                            selectedMenuPhotoItem = nil
                            selectedMenuPhotoData = nil
                        }
                        .font(.caption)
                    }
                }

                Button {
                    Task {
                        menuRecommendation = await viewModel.recommendMenuMeal(
                            menuText: menuTextInput,
                            menuImageData: selectedMenuPhotoData,
                            goal: goal,
                            consumedToday: consumedTodayMacroTotal,
                            settings: settings
                        )
                    }
                } label: {
                    if viewModel.isBusy {
                        HStack {
                            ProgressView()
                                .tint(.white)
                            Text("Analyzing Menu...")
                        }
                    } else {
                        Text("Recommend Best Meal")
                    }
                }
                .buttonStyle(PocketChefPrimaryButtonStyle())
                .disabled(
                    (menuTextInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && selectedMenuPhotoData == nil)
                    || viewModel.isBusy
                )

                if let recommendation = menuRecommendation {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(recommendation.recommendedMealName)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text("Fit score \(Int(recommendation.fitScore * 100))%")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(PocketChefPalette.primary)
                            }
                            Spacer()
                        }

                        Text("P \(Int(recommendation.estimatedMacros.proteinG))g • C \(Int(recommendation.estimatedMacros.carbsG))g • F \(Int(recommendation.estimatedMacros.fatG))g • \(Int(recommendation.estimatedMacros.calories)) kcal")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Text(recommendation.rationale)
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        if !recommendation.alternatives.isEmpty {
                            Text("Alternatives: \(recommendation.alternatives.joined(separator: ", "))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }

                        Button("Use In Food Log") {
                            foodEntryText = recommendation.recommendedMealName
                            selectedFoodPhotoData = selectedMenuPhotoData
                        }
                        .buttonStyle(PocketChefSecondaryButtonStyle())
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(.white.opacity(0.52))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                if !todayFoodLogs.isEmpty {
                    Divider()
                    Text("Today Logged")
                        .font(.headline.weight(.semibold))
                        .fontDesign(.rounded)

                    ForEach(Array(todayFoodLogs.prefix(3))) { log in
                        Button {
                            editingFoodLog = log
                        } label: {
                            HStack(alignment: .top, spacing: 8) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(log.estimatedTitle)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Text("P \(Int(log.proteinG))g • C \(Int(log.carbsG))g • F \(Int(log.fatG))g • \(Int(log.calories)) kcal")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text("Tap to edit")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(PocketChefPalette.accent)
                                }

                                Spacer(minLength: 0)

                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.secondary)
                                    .padding(.top, 3)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .background(.white.opacity(0.52))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var photoSourcePopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Add Photo")
                .font(.headline.weight(.bold))
                .fontDesign(.rounded)

            Text("Choose how to add your meal photo.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Button {
                showingPhotoSourceDialog = false
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    showingCameraCapture = true
                } else {
                    viewModel.errorMessage = "Camera is unavailable on this device."
                }
            } label: {
                Label("Take Photo", systemImage: "camera")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(PocketChefSecondaryButtonStyle())

            Button {
                showingPhotoSourceDialog = false
                showingPhotoLibraryPicker = true
            } label: {
                Label("Upload Photo", systemImage: "photo")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(PocketChefSecondaryButtonStyle())
        }
        .padding(14)
        .frame(width: 250)
    }

    private var menuPhotoSourcePopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Add Menu Photo")
                .font(.headline.weight(.bold))
                .fontDesign(.rounded)

            Text("Choose how to add the restaurant menu.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Button {
                showingMenuPhotoSourceDialog = false
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    showingMenuCameraCapture = true
                } else {
                    viewModel.errorMessage = "Camera is unavailable on this device."
                }
            } label: {
                Label("Take Photo", systemImage: "camera")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(PocketChefSecondaryButtonStyle())

            Button {
                showingMenuPhotoSourceDialog = false
                showingMenuPhotoLibraryPicker = true
            } label: {
                Label("Upload Photo", systemImage: "photo")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(PocketChefSecondaryButtonStyle())
        }
        .padding(14)
        .frame(width: 250)
    }

    private var todayPlan: MealPlanDay? {
        guard let week = viewModel.weeklyPlan else { return nil }
        let calendar = Calendar.current
        return week.days.first { calendar.isDateInToday($0.date) }
    }

    private var todayFoodLogs: [FoodIntakeLog] {
        let calendar = Calendar.current
        return foodLogs.filter { calendar.isDateInToday($0.consumedAt) }
    }

    private var plannedTodayMacroTotal: MacroBreakdown {
        todayPlan?.macroTotal ?? .zero
    }

    private var loggedTodayMacroTotal: MacroBreakdown {
        todayFoodLogs.reduce(.zero) { partial, log in
            partial + log.macros
        }
    }

    private var consumedTodayMacroTotal: MacroBreakdown {
        loggedTodayMacroTotal
    }

    private var urgentItems: [PantryItem] {
        pantryItems
            .filter { $0.wasteStatusEnum == .active }
            .sorted { $0.urgencyScore > $1.urgencyScore }
            .prefix(5)
            .map { $0 }
    }

    private var nextMeal: PlannedMeal? {
        guard let week = viewModel.weeklyPlan else { return nil }
        let sortedDays = week.days.sorted { $0.date < $1.date }
        for day in sortedDays {
            if day.date >= Calendar.current.startOfDay(for: .now), let meal = day.meals.first {
                return meal
            }
        }
        return sortedDays.last?.meals.first
    }

    private func prepareCookNowRecipe() async {
        guard !urgentItems.isEmpty else { return }
        isPreparingCookNowRecipe = true
        defer { isPreparingCookNowRecipe = false }

        let recipe = await viewModel.recipeForUrgentCookNow(
            urgentPantryItems: urgentItems,
            pantryItems: pantryItems,
            goal: goal,
            settings: settings
        )

        if let recipe {
            cookNowRecipe = recipe
        } else {
            viewModel.errorMessage = "Couldn't find a recipe for those ingredients right now."
        }
    }
}

private struct FoodIntakeLogEditorSheet: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    let log: FoodIntakeLog

    @State private var title: String
    @State private var entryText: String
    @State private var proteinText: String
    @State private var carbsText: String
    @State private var fatText: String
    @State private var caloriesText: String

    init(log: FoodIntakeLog) {
        self.log = log
        _title = State(initialValue: log.estimatedTitle)
        _entryText = State(initialValue: log.entryText)
        _proteinText = State(initialValue: Self.formatDecimal(log.proteinG))
        _carbsText = State(initialValue: Self.formatDecimal(log.carbsG))
        _fatText = State(initialValue: Self.formatDecimal(log.fatG))
        _caloriesText = State(initialValue: Self.formatDecimal(log.calories))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Meal") {
                    TextField("Title", text: $title)
                    TextField("What did you eat?", text: $entryText, axis: .vertical)
                        .lineLimit(2...5)
                }

                Section("Macros") {
                    macroField("Protein (g)", text: $proteinText)
                    macroField("Carbs (g)", text: $carbsText)
                    macroField("Fat (g)", text: $fatText)
                    macroField("Calories", text: $caloriesText)
                }

                Section {
                    Button("Save Changes") {
                        let updated = viewModel.updateFoodIntakeLog(
                            log,
                            estimatedTitle: title,
                            entryText: entryText,
                            macros: MacroBreakdown(
                                proteinG: parseNumber(proteinText),
                                carbsG: parseNumber(carbsText),
                                fatG: parseNumber(fatText),
                                calories: parseNumber(caloriesText)
                            ),
                            modelContext: modelContext
                        )

                        if updated {
                            dismiss()
                        }
                    }

                    Button("Delete Entry", role: .destructive) {
                        modelContext.delete(log)
                        try? modelContext.save()
                        dismiss()
                    }
                }
            }
            .navigationTitle("Edit Logged Meal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        dismiss()
                    }
                }
            }
        }
    }

    private func macroField(_ title: String, text: Binding<String>) -> some View {
        TextField(title, text: text)
            .keyboardType(.decimalPad)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
    }

    private func parseNumber(_ text: String) -> Double {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        return Double(cleaned) ?? 0
    }

    private static func formatDecimal(_ value: Double) -> String {
        let rounded = round(value * 10) / 10
        if abs(rounded.rounded() - rounded) < 0.0001 {
            return String(Int(rounded.rounded()))
        }
        return String(format: "%.1f", rounded)
    }
}

private struct MacroProgressCard: View {
    let total: MacroBreakdown
    let planned: MacroBreakdown
    let logged: MacroBreakdown
    let goal: MacroGoal

    var body: some View {
        PocketChefCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("Daily Macro Progress")
                    .font(.title3.weight(.bold))
                    .fontDesign(.rounded)

                HStack(spacing: 8) {
                    PocketChefChip(text: "Planned \(Int(planned.calories)) kcal", color: PocketChefPalette.primary)
                    if logged.calories > 0 {
                        PocketChefChip(text: "Logged \(Int(logged.calories)) kcal", color: PocketChefPalette.accent)
                    }
                }

                macroRow(title: "Protein", value: total.proteinG, target: Double(goal.proteinG), color: .blue)
                macroRow(title: "Carbs", value: total.carbsG, target: Double(goal.carbsG), color: .green)
                macroRow(title: "Fat", value: total.fatG, target: Double(goal.fatG), color: .orange)
                macroRow(title: "Calories", value: total.calories, target: Double(goal.calories), color: .red)
            }
        }
    }

    @ViewBuilder
    private func macroRow(title: String, value: Double, target: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title)
                Spacer()
                Text("\(Int(value))/\(Int(target))")
                    .font(.caption.weight(.semibold))
            }

            ProgressView(value: min(max(value / max(target, 1), 0), 1.2))
                .tint(color)
        }
    }
}

private struct CameraCapturePicker: UIViewControllerRepresentable {
    @Environment(\.dismiss) private var dismiss
    @Binding var capturedPhotoData: Data?

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let parent: CameraCapturePicker

        init(parent: CameraCapturePicker) {
            self.parent = parent
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let image = info[.originalImage] as? UIImage {
                parent.capturedPhotoData = image.jpegData(compressionQuality: 0.65)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        picker.allowsEditing = false
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {
        _ = uiViewController
        _ = context
    }
}
