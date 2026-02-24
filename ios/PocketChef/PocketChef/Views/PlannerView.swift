import SwiftUI
import SwiftData

struct PlannerView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @Environment(\.modelContext) private var modelContext
    @Query(sort: [SortDescriptor(\UserSavedMeal.updatedAt, order: .reverse)])
    private var savedMeals: [UserSavedMeal]

    let goal: MacroGoal
    let settings: AppSettings
    let pantryItems: [PantryItem]

    @State private var mealSwapContext: MealSwapContext?
    @State private var expandedDayIDs: Set<UUID> = []

    private var enabledSlots: [MealSlot] {
        MealSlot.allCases.filter { settings.includeSnack || $0 != .snack }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                PocketChefBackground()

                VStack(spacing: 12) {
                    PocketChefCard {
                        VStack(spacing: 10) {
                            Text("Weekly macro and waste-aware plan")
                                .font(.headline.weight(.semibold))
                                .fontDesign(.rounded)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            Button("Auto-Generate This Week") {
                                Task {
                                    await viewModel.generateWeekPlan(
                                        startDate: .now,
                                        mealSlots: enabledSlots,
                                        pantryItems: pantryItems,
                                        goal: goal,
                                        settings: settings,
                                        modelContext: modelContext
                                    )
                                }
                            }
                            .buttonStyle(PocketChefPrimaryButtonStyle())

                            if viewModel.isBusy {
                                ProgressView("Building weekly plan...")
                                    .font(.caption)
                            }

                            if let week = viewModel.weeklyPlan {
                                Button {
                                    let addedCount = viewModel.addAllMissingItemsToShoppingList(
                                        pantryItems: pantryItems,
                                        settings: settings
                                    )
                                    if addedCount > 0 {
                                        viewModel.selectedTab = .shopping
                                    }
                                } label: {
                                    Label(
                                        missingShoppingCount > 0
                                        ? "Add Missing Items to Shopping (\(missingShoppingCount))"
                                        : "No Missing Items to Add",
                                        systemImage: "cart.badge.plus"
                                    )
                                }
                                .buttonStyle(PocketChefSecondaryButtonStyle())
                                .disabled(missingShoppingCount == 0)

                                HStack(spacing: 8) {
                                    Button("Expand all") {
                                        withAnimation(.easeInOut(duration: 0.2)) {
                                            expandedDayIDs = Set(week.days.map(\.id))
                                        }
                                    }
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(PocketChefPalette.primary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(.white.opacity(0.62))
                                    .clipShape(Capsule())

                                    Button("Collapse all") {
                                        withAnimation(.easeInOut(duration: 0.2)) {
                                            expandedDayIDs.removeAll()
                                            if let today = week.days.first(where: { Calendar.current.isDateInToday($0.date) }) {
                                                expandedDayIDs.insert(today.id)
                                            } else if let first = week.days.first {
                                                expandedDayIDs.insert(first.id)
                                            }
                                        }
                                    }
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(.white.opacity(0.62))
                                    .clipShape(Capsule())

                                    Spacer()
                                }
                            }
                        }
                    }
                    .padding(.horizontal, PocketChefLayout.screenHorizontalPadding)

                    if let week = viewModel.weeklyPlan {
                        List {
                            ForEach(week.days) { day in
                                dayCard(day)
                                .listRowBackground(Color.clear)
                                .listRowInsets(EdgeInsets(top: 8, leading: PocketChefLayout.screenHorizontalPadding, bottom: 8, trailing: PocketChefLayout.screenHorizontalPadding))
                            }
                        }
                        .listStyle(.plain)
                        .scrollContentBackground(.hidden)
                    } else {
                        ContentUnavailableView("No Weekly Plan", systemImage: "calendar", description: Text("Generate a weekly plan and then swap meals or adjust servings."))
                    }
                }
            }
            .navigationTitle("Weekly Planner")
        }
        .onAppear {
            syncExpandedDays(with: viewModel.weeklyPlan)
        }
        .onChange(of: viewModel.weeklyPlan?.weekStartDate) { _, _ in
            syncExpandedDays(with: viewModel.weeklyPlan)
        }
        .onChange(of: viewModel.weeklyPlan?.days.count) { _, _ in
            syncExpandedDays(with: viewModel.weeklyPlan)
        }
        .sheet(item: $mealSwapContext) { context in
            NavigationStack {
                List {
                    let generatedAlternatives = Array(
                        viewModel
                            .alternateRecipes(for: context.meal)
                            .prefix(AppViewModel.minimumSwapAlternatives)
                    )
                    let savedMealAlternatives = savedMeals
                        .filter { $0.mealSlotEnum == context.meal.slot }
                        .map(\.asRecipe)
                        .filter { $0.id != context.meal.recipe.id }

                    if generatedAlternatives.isEmpty && savedMealAlternatives.isEmpty {
                        ContentUnavailableView(
                            "No Alternatives Yet",
                            systemImage: "list.bullet.rectangle",
                            description: Text("Generate recipes or add your own saved meals to swap this \(context.meal.slot.title.lowercased()) meal.")
                        )
                    } else {
                        if !generatedAlternatives.isEmpty {
                            Section("Suggested Recipes") {
                                ForEach(generatedAlternatives) { candidate in
                                    Button {
                                        viewModel.replaceMeal(
                                            dayID: context.dayID,
                                            mealID: context.meal.id,
                                            with: candidate,
                                            pantryItems: pantryItems,
                                            settings: settings,
                                            modelContext: modelContext
                                        )
                                        mealSwapContext = nil
                                    } label: {
                                        VStack(alignment: .leading, spacing: 6) {
                                            Text(candidate.title)
                                                .foregroundStyle(.primary)
                                            Text("P \(Int(candidate.macrosPerServing.proteinG))g • C \(Int(candidate.macrosPerServing.carbsG))g • F \(Int(candidate.macrosPerServing.fatG))g")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                            Text(candidate.dietTags.joined(separator: " • "))
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                        }

                        if !generatedAlternatives.isEmpty && !savedMealAlternatives.isEmpty {
                            Divider()
                                .overlay(Color.secondary.opacity(0.25))
                        }

                        if !savedMealAlternatives.isEmpty {
                            Section("Your Saved Meals") {
                                ForEach(savedMealAlternatives) { candidate in
                                    Button {
                                        viewModel.replaceMeal(
                                            dayID: context.dayID,
                                            mealID: context.meal.id,
                                            with: candidate,
                                            pantryItems: pantryItems,
                                            settings: settings,
                                            modelContext: modelContext
                                        )
                                        mealSwapContext = nil
                                    } label: {
                                        VStack(alignment: .leading, spacing: 6) {
                                            HStack {
                                                Text(candidate.title)
                                                    .foregroundStyle(.primary)
                                                Spacer()
                                                Text("Saved")
                                                    .font(.caption2.weight(.semibold))
                                                    .foregroundStyle(PocketChefPalette.accent)
                                            }
                                            Text("P \(Int(candidate.macrosPerServing.proteinG))g • C \(Int(candidate.macrosPerServing.carbsG))g • F \(Int(candidate.macrosPerServing.fatG))g")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                .navigationTitle("Swap \(context.meal.slot.title)")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") {
                            mealSwapContext = nil
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Refresh Options") {
                            Task {
                                await viewModel.loadRecipes(
                                    for: context.meal.slot,
                                    pantryItems: pantryItems,
                                    goal: goal,
                                    settings: settings
                                )
                            }
                        }
                    }
                }
            }
        }
    }

    private func macroDeltas(for total: MacroBreakdown) -> [PlannerMacroDelta] {
        [
            makeDelta(label: "Protein", value: total.proteinG, target: Double(goal.proteinG), unit: "g"),
            makeDelta(label: "Carbs", value: total.carbsG, target: Double(goal.carbsG), unit: "g"),
            makeDelta(label: "Fat", value: total.fatG, target: Double(goal.fatG), unit: "g"),
            makeDelta(label: "Calories", value: total.calories, target: Double(goal.calories), unit: "kcal"),
        ]
    }

    private func makeDelta(label: String, value: Double, target: Double, unit: String) -> PlannerMacroDelta {
        if MacroEvaluator.withinTolerance(value: value, target: target, tolerancePercent: Double(goal.tolerancePercent)) {
            return PlannerMacroDelta(
                label: label,
                detail: "On target",
                color: .green
            )
        }

        let difference = target - value
        let prefix = difference >= 0 ? "+" : "-"
        let amount = Int(abs(difference).rounded())
        return PlannerMacroDelta(
            label: label,
            detail: "\(prefix)\(amount)\(unit)",
            color: difference >= 0 ? .blue : .orange
        )
    }

    private var missingShoppingCount: Int {
        viewModel.shoppingList.filter { $0.missingQtyBaseUnit > 0 }.count
    }

    private func dayCard(_ day: MealPlanDay) -> some View {
        let eval = MacroEvaluator.evaluateDaily(total: day.macroTotal, goal: goal)
        let expanded = expandedDayIDs.contains(day.id)

        return PocketChefCard {
            VStack(alignment: .leading, spacing: expanded ? 12 : 6) {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        if expanded {
                            expandedDayIDs.remove(day.id)
                        } else {
                            expandedDayIDs.insert(day.id)
                        }
                    }
                } label: {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(formattedPlannerDay(day.date))
                                .font(.headline.weight(.bold))
                                .fontDesign(.rounded)
                                .foregroundStyle(.primary)
                            Text("\(day.meals.count) meals planned")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer(minLength: 8)

                        VStack(alignment: .trailing, spacing: 4) {
                            Text(eval.allMatch ? "Within ±\(goal.tolerancePercent)%" : "Off target")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(eval.allMatch ? .green : .orange)
                            Text("\(Int(day.macroTotal.calories.rounded())) kcal planned")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }

                        Image(systemName: expanded ? "chevron.up.circle.fill" : "chevron.down.circle.fill")
                            .foregroundStyle(PocketChefPalette.accent)
                            .font(.title3)
                    }
                }
                .buttonStyle(.plain)

                if expanded {
                    ForEach(day.meals) { meal in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                PocketChefChip(text: meal.slot.title, color: PocketChefPalette.accent)
                                Spacer()
                                Button("Swap") {
                                    mealSwapContext = MealSwapContext(dayID: day.id, meal: meal)
                                }
                                .buttonStyle(PocketChefSecondaryButtonStyle())
                            }

                            Text(meal.recipe.title)
                                .font(.body.weight(.medium))

                            Stepper(
                                "Servings: \(UnitConverter.format(meal.servingMultiplier))x",
                                value: Binding(
                                    get: { meal.servingMultiplier },
                                    set: { newValue in
                                        viewModel.updateServingMultiplier(
                                            dayID: day.id,
                                            mealID: meal.id,
                                            multiplier: newValue,
                                            pantryItems: pantryItems,
                                            settings: settings,
                                            modelContext: modelContext
                                        )
                                    }
                                ),
                                in: 0.5...4.0,
                                step: 0.5
                            )
                        }
                        .padding(10)
                        .background(.white.opacity(0.5))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    HStack {
                        Text("Daily target")
                        Spacer()
                        Text(eval.allMatch ? "Within ±\(goal.tolerancePercent)%" : "Off target")
                            .foregroundStyle(eval.allMatch ? .green : .orange)
                            .font(.caption.weight(.semibold))
                    }

                    if !eval.allMatch {
                        VStack(alignment: .leading, spacing: 10) {
                            LazyVGrid(
                                columns: [GridItem(.adaptive(minimum: 130), spacing: 8)],
                                alignment: .leading,
                                spacing: 8
                            ) {
                                ForEach(macroDeltas(for: day.macroTotal), id: \.label) { delta in
                                    PlannerMacroDeltaChip(delta: delta)
                                }
                            }

                            Button("Auto-Tune Day to Target") {
                                viewModel.autoTuneDayToTarget(
                                    dayID: day.id,
                                    goal: goal,
                                    pantryItems: pantryItems,
                                    settings: settings,
                                    modelContext: modelContext
                                )
                            }
                            .buttonStyle(PocketChefPrimaryButtonStyle())

                            Text("Adjusts servings across meals in 0.5x steps to get closer to your target.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private func syncExpandedDays(with week: MealPlanWeek?) {
        guard let week else {
            expandedDayIDs.removeAll()
            return
        }

        let weekIDs = Set(week.days.map(\.id))
        expandedDayIDs = expandedDayIDs.intersection(weekIDs)

        guard !week.days.isEmpty, expandedDayIDs.isEmpty else { return }

        if let today = week.days.first(where: { Calendar.current.isDateInToday($0.date) }) {
            expandedDayIDs.insert(today.id)
        }
        if let first = week.days.first {
            expandedDayIDs.insert(first.id)
        }
    }

    private func formattedPlannerDay(_ date: Date) -> String {
        Self.dayTitleFormatter.string(from: date)
    }

    private static let dayTitleFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale.current
        formatter.setLocalizedDateFormatFromTemplate("EEEE d MMM")
        return formatter
    }()
}

private struct MealSwapContext: Identifiable {
    let dayID: UUID
    let meal: PlannedMeal

    var id: UUID { meal.id }
}

private struct PlannerMacroDelta {
    let label: String
    let detail: String
    let color: Color
}

private struct PlannerMacroDeltaChip: View {
    let delta: PlannerMacroDelta

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(delta.label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(delta.detail)
                .font(.caption.weight(.bold))
                .foregroundStyle(delta.color)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.62))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
