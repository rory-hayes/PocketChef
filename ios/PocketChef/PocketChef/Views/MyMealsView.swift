import SwiftUI
import SwiftData

struct SavedMealsLibraryView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @Environment(\.dismiss) private var dismiss

    @Query(sort: [SortDescriptor(\UserSavedMeal.updatedAt, order: .reverse)])
    private var savedMeals: [UserSavedMeal]

    let screenTitle: String
    let showDoneButton: Bool

    @State private var showingCreateMeal = false

    init(screenTitle: String = "Saved Meals", showDoneButton: Bool = true) {
        self.screenTitle = screenTitle
        self.showDoneButton = showDoneButton
    }

    var body: some View {
        NavigationStack {
            ZStack {
                PocketChefBackground()

                if savedMeals.isEmpty {
                    VStack(spacing: 14) {
                        ContentUnavailableView(
                            "No Saved Meals",
                            systemImage: "fork.knife.circle",
                            description: Text("Create your first meal with ingredients, then reuse it in your planner.")
                        )

                        Button("Add Meal Now") {
                            showingCreateMeal = true
                        }
                        .buttonStyle(PocketChefPrimaryButtonStyle())
                        .padding(.horizontal, PocketChefLayout.screenHorizontalPadding)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                } else {
                    List {
                        ForEach(savedMeals) { meal in
                            NavigationLink {
                                SavedMealDetailView(meal: meal)
                            } label: {
                                PocketChefCard {
                                    VStack(alignment: .leading, spacing: 8) {
                                        HStack {
                                            Text(meal.name)
                                                .font(.headline.weight(.semibold))
                                            Spacer()
                                            PocketChefChip(text: meal.mealSlotEnum.title, color: PocketChefPalette.accent)
                                        }

                                        Text("P \(Int(meal.proteinG))g • C \(Int(meal.carbsG))g • F \(Int(meal.fatG))g • \(Int(meal.calories)) kcal")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)

                                        Text("\(meal.ingredients.count) ingredients")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .listRowBackground(Color.clear)
                            .listRowInsets(
                                EdgeInsets(
                                    top: 6,
                                    leading: PocketChefLayout.screenHorizontalPadding,
                                    bottom: 6,
                                    trailing: PocketChefLayout.screenHorizontalPadding
                                )
                            )
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .navigationTitle(screenTitle)
            .toolbar {
                if showDoneButton {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") {
                            dismiss()
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        showingCreateMeal = true
                    }
                }
            }
            .sheet(isPresented: $showingCreateMeal) {
                AddMealBuilderView()
                    .environmentObject(viewModel)
            }
        }
    }
}

struct SavedMealDetailView: View {
    @EnvironmentObject private var viewModel: AppViewModel

    let meal: UserSavedMeal

    @State private var showingEditMeal = false

    var body: some View {
        ZStack {
            PocketChefBackground()

            ScrollView {
                VStack(spacing: 14) {
                    PocketChefCard {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(meal.name)
                                .font(.system(size: 28, weight: .bold, design: .rounded))

                            HStack(spacing: 8) {
                                PocketChefChip(text: meal.mealSlotEnum.title, color: PocketChefPalette.accent)
                                PocketChefChip(text: "\(Int(meal.calories)) kcal", color: PocketChefPalette.secondary)
                            }

                            Text("P \(Int(meal.proteinG))g • C \(Int(meal.carbsG))g • F \(Int(meal.fatG))g")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(PocketChefPalette.primary)
                        }
                    }

                    PocketChefCard {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Ingredients")
                                .font(.headline.weight(.bold))
                                .fontDesign(.rounded)

                            ForEach(meal.ingredients) { ingredient in
                                Text("• \(ingredient.name): \(UnitConverter.format(ingredient.quantityBaseUnit)) \(ingredient.baseUnit)")
                                    .font(.subheadline)
                            }
                        }
                    }

                    if !meal.savedInstructions.isEmpty {
                        PocketChefCard {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Instructions")
                                    .font(.headline.weight(.bold))
                                    .fontDesign(.rounded)

                                ForEach(Array(meal.savedInstructions.enumerated()), id: \.offset) { index, step in
                                    Text("\(index + 1). \(step)")
                                        .font(.subheadline)
                                }
                            }
                        }
                    }

                    if !meal.savedDietTags.isEmpty {
                        PocketChefCard {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Tags")
                                    .font(.headline.weight(.bold))
                                    .fontDesign(.rounded)
                                Text(meal.savedDietTags.joined(separator: " • "))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .padding(PocketChefLayout.screenHorizontalPadding)
                .padding(.vertical, 10)
            }
        }
        .navigationTitle("Meal")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Edit") {
                    showingEditMeal = true
                }
            }
        }
        .sheet(isPresented: $showingEditMeal) {
            EditSavedMealView(meal: meal)
                .environmentObject(viewModel)
        }
    }
}

private struct EditSavedMealView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    let meal: UserSavedMeal

    @State private var mealName: String
    @State private var mealSlot: MealSlot
    @State private var ingredientDrafts: [SavedMealIngredientDraft]
    @State private var estimatedMacros: MacroBreakdown?

    private let unitOptions = ["g", "ml", "count", "oz", "lb", "cup", "tbsp", "tsp"]

    init(meal: UserSavedMeal) {
        self.meal = meal
        _mealName = State(initialValue: meal.name)
        _mealSlot = State(initialValue: meal.mealSlotEnum)

        let drafts = meal.ingredients.map { ingredient in
            SavedMealIngredientDraft(
                name: ingredient.name,
                quantity: UnitConverter.format(ingredient.quantityBaseUnit),
                unit: ingredient.baseUnit
            )
        }
        _ingredientDrafts = State(initialValue: drafts.isEmpty ? [SavedMealIngredientDraft()] : drafts)
        _estimatedMacros = State(initialValue: meal.macros)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                PocketChefBackground()

                ScrollView {
                    VStack(spacing: 14) {
                        PocketChefCard {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Meal details")
                                    .font(.headline.weight(.bold))

                                TextField("Meal name", text: $mealName)
                                    .textFieldStyle(.roundedBorder)

                                Picker("Meal slot", selection: $mealSlot) {
                                    ForEach(MealSlot.allCases) { slot in
                                        Text(slot.title).tag(slot)
                                    }
                                }
                                .pickerStyle(.segmented)
                            }
                        }

                        PocketChefCard {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text("Ingredients")
                                        .font(.headline.weight(.bold))
                                    Spacer()
                                    Button("Add Ingredient") {
                                        ingredientDrafts.append(SavedMealIngredientDraft())
                                    }
                                    .font(.caption.weight(.semibold))
                                }

                                ForEach($ingredientDrafts) { $draft in
                                    SavedMealIngredientRow(
                                        draft: $draft,
                                        unitOptions: unitOptions,
                                        canRemove: ingredientDrafts.count > 1
                                    ) {
                                        if let idx = ingredientDrafts.firstIndex(where: { $0.id == draft.id }) {
                                            ingredientDrafts.remove(at: idx)
                                        }
                                    }
                                }

                                Button("Recalculate Macros") {
                                    Task {
                                        estimatedMacros = await viewModel.estimateSavedMealComputation(
                                            ingredients: parsedIngredients
                                        )?.macros
                                    }
                                }
                                .buttonStyle(PocketChefSecondaryButtonStyle())
                                .disabled(parsedIngredients.isEmpty || viewModel.isBusy)
                            }
                        }

                        if let estimatedMacros {
                            PocketChefCard {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("Estimated macros per meal")
                                        .font(.headline.weight(.bold))
                                    Text("P \(Int(estimatedMacros.proteinG))g • C \(Int(estimatedMacros.carbsG))g • F \(Int(estimatedMacros.fatG))g • \(Int(estimatedMacros.calories)) kcal")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(PocketChefPalette.primary)
                                }
                            }
                        }

                        Button {
                            Task {
                                let updated = await viewModel.updateSavedMeal(
                                    meal,
                                    name: mealName,
                                    slot: mealSlot,
                                    ingredients: parsedIngredients,
                                    modelContext: modelContext
                                )
                                if updated {
                                    dismiss()
                                }
                            }
                        } label: {
                            if viewModel.isBusy {
                                HStack {
                                    ProgressView()
                                        .tint(.white)
                                    Text("Saving Changes...")
                                }
                            } else {
                                Text("Save Changes")
                            }
                        }
                        .buttonStyle(PocketChefPrimaryButtonStyle())
                        .disabled(mealName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || parsedIngredients.isEmpty || viewModel.isBusy)
                    }
                    .padding(PocketChefLayout.screenHorizontalPadding)
                    .padding(.vertical, 10)
                }
            }
            .navigationTitle("Edit Meal")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
        }
    }

    private var parsedIngredients: [SavedMealIngredientInput] {
        ingredientDrafts.compactMap { draft in
            let trimmedName = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedName.isEmpty, let quantity = parseQuantity(draft.quantity), quantity > 0 else {
                return nil
            }
            return SavedMealIngredientInput(
                name: trimmedName,
                quantity: quantity,
                unit: draft.unit
            )
        }
    }

    private func parseQuantity(_ text: String) -> Double? {
        Double(text.replacingOccurrences(of: ",", with: "."))
    }
}

struct AddMealBuilderView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var mealName = ""
    @State private var mealSlot: MealSlot = .lunch
    @State private var ingredientDrafts: [SavedMealIngredientDraft] = [SavedMealIngredientDraft()]
    @State private var estimatedMacros: MacroBreakdown?

    private let unitOptions = ["g", "ml", "count", "oz", "lb", "cup", "tbsp", "tsp"]

    var body: some View {
        NavigationStack {
            ZStack {
                PocketChefBackground()

                ScrollView {
                    VStack(spacing: 14) {
                        PocketChefCard {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Meal details")
                                    .font(.headline.weight(.bold))

                                TextField("Meal name", text: $mealName)
                                    .textFieldStyle(.roundedBorder)

                                Picker("Meal slot", selection: $mealSlot) {
                                    ForEach(MealSlot.allCases) { slot in
                                        Text(slot.title).tag(slot)
                                    }
                                }
                                .pickerStyle(.segmented)
                            }
                        }

                        PocketChefCard {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text("Ingredients")
                                        .font(.headline.weight(.bold))
                                    Spacer()
                                    Button("Add Ingredient") {
                                        ingredientDrafts.append(SavedMealIngredientDraft())
                                    }
                                    .font(.caption.weight(.semibold))
                                }

                                ForEach($ingredientDrafts) { $draft in
                                    SavedMealIngredientRow(
                                        draft: $draft,
                                        unitOptions: unitOptions,
                                        canRemove: ingredientDrafts.count > 1
                                    ) {
                                        if let idx = ingredientDrafts.firstIndex(where: { $0.id == draft.id }) {
                                            ingredientDrafts.remove(at: idx)
                                        }
                                    }
                                }

                                Button("Calculate Macros") {
                                    Task {
                                        estimatedMacros = await viewModel.estimateSavedMealComputation(
                                            ingredients: parsedIngredients
                                        )?.macros
                                    }
                                }
                                .buttonStyle(PocketChefSecondaryButtonStyle())
                                .disabled(parsedIngredients.isEmpty || viewModel.isBusy)
                            }
                        }

                        if let estimatedMacros {
                            PocketChefCard {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("Estimated macros per meal")
                                        .font(.headline.weight(.bold))
                                    Text("P \(Int(estimatedMacros.proteinG))g • C \(Int(estimatedMacros.carbsG))g • F \(Int(estimatedMacros.fatG))g • \(Int(estimatedMacros.calories)) kcal")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(PocketChefPalette.primary)
                                }
                            }
                        }

                        Button {
                            Task {
                                let savedMeal = await viewModel.createSavedMeal(
                                    name: mealName,
                                    slot: mealSlot,
                                    ingredients: parsedIngredients,
                                    modelContext: modelContext
                                )
                                if savedMeal != nil {
                                    dismiss()
                                }
                            }
                        } label: {
                            if viewModel.isBusy {
                                HStack {
                                    ProgressView()
                                        .tint(.white)
                                    Text("Saving Meal...")
                                }
                            } else {
                                Text("Save Meal")
                            }
                        }
                        .buttonStyle(PocketChefPrimaryButtonStyle())
                        .disabled(mealName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || parsedIngredients.isEmpty || viewModel.isBusy)
                    }
                    .padding(PocketChefLayout.screenHorizontalPadding)
                    .padding(.vertical, 10)
                }
            }
            .navigationTitle("Create Meal")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
        }
    }

    private var parsedIngredients: [SavedMealIngredientInput] {
        ingredientDrafts.compactMap { draft in
            let trimmedName = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedName.isEmpty, let quantity = parseQuantity(draft.quantity), quantity > 0 else {
                return nil
            }
            return SavedMealIngredientInput(
                name: trimmedName,
                quantity: quantity,
                unit: draft.unit
            )
        }
    }

    private func parseQuantity(_ text: String) -> Double? {
        Double(text.replacingOccurrences(of: ",", with: "."))
    }
}

private struct SavedMealIngredientRow: View {
    @Binding var draft: SavedMealIngredientDraft
    let unitOptions: [String]
    let canRemove: Bool
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            TextField("Ingredient", text: $draft.name)
                .textFieldStyle(.roundedBorder)

            TextField("Qty", text: $draft.quantity)
                .keyboardType(.decimalPad)
                .textFieldStyle(.roundedBorder)
                .frame(width: 70)

            Menu {
                ForEach(unitOptions, id: \.self) { unit in
                    Button(unit) {
                        draft.unit = unit
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(draft.unit)
                        .font(.caption.weight(.semibold))
                    Image(systemName: "chevron.down")
                        .font(.caption2)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(PocketChefPalette.primary.opacity(0.11))
                .clipShape(Capsule())
            }

            if canRemove {
                Button(role: .destructive, action: onRemove) {
                    Image(systemName: "minus.circle.fill")
                        .foregroundStyle(.red)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct SavedMealIngredientDraft: Identifiable {
    var id: UUID = UUID()
    var name: String = ""
    var quantity: String = ""
    var unit: String = "g"
}
