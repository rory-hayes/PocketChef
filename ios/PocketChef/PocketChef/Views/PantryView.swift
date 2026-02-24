import SwiftUI
import SwiftData

struct PantryView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @Environment(\.modelContext) private var modelContext

    @Query(sort: [SortDescriptor(\PantryItem.updatedAt, order: .reverse)])
    private var pantryItems: [PantryItem]

    let settings: AppSettings

    @State private var showingAddItem = false
    @State private var selectedEditItem: PantryItem?
    @State private var selectedWasteItem: PantryItem?
    @State private var wasteAmount = ""
    @State private var wasteReason = "spoiled"
    @State private var recentlyAddedShoppingItemID: UUID?

    private let wasteReasons = ["spoiled", "snacked", "other"]

    var body: some View {
        NavigationStack {
            ZStack {
                PocketChefBackground()

                List {
                    ForEach(pantryItems) { item in
                        PocketChefCard {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(alignment: .top) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(item.name)
                                            .font(.headline.weight(.semibold))
                                            .fontDesign(.rounded)
                                        Text(item.source.capitalized.replacingOccurrences(of: "_", with: " "))
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(
                                        UnitConverter.fromBaseUnit(
                                            quantity: item.quantityBaseUnit,
                                            baseUnit: item.baseUnit,
                                            preference: settings.unitPreferenceEnum
                                        )
                                    )
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(PocketChefPalette.primary)
                                }

                                HStack(spacing: 8) {
                                    PocketChefChip(text: "Age \(item.daysInKitchen)d", color: PocketChefPalette.accent)
                                    PocketChefChip(text: "Shelf \(item.estimatedShelfLifeDays)d", color: PocketChefPalette.secondary)
                                    PocketChefChip(text: "Urgency \(Int(item.urgencyScore * 100))%", color: .orange)
                                }

                                if item.quantityBaseUnit <= 0 {
                                    HStack(spacing: 10) {
                                        Text("Depleted")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.red)

                                        Spacer()

                                        Button {
                                            addDepletedItemToShoppingList(item)
                                        } label: {
                                            Label("Add to Shopping List", systemImage: "cart.badge.plus")
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(PocketChefPalette.primary)
                                        }
                                        .buttonStyle(.plain)
                                    }

                                    if recentlyAddedShoppingItemID == item.id {
                                        Text("Added to shopping list.")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(PocketChefPalette.primary)
                                            .transition(.opacity)
                                    }
                                }
                            }
                        }
                        .listRowInsets(EdgeInsets(top: 8, leading: PocketChefLayout.screenHorizontalPadding, bottom: 8, trailing: PocketChefLayout.screenHorizontalPadding))
                        .listRowBackground(Color.clear)
                        .swipeActions(edge: .trailing) {
                            Button("Edit") {
                                selectedEditItem = item
                            }
                            .tint(.blue)

                            Button("Waste") {
                                selectedWasteItem = item
                                wasteAmount = ""
                                wasteReason = "spoiled"
                            }
                            .tint(.orange)
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .overlay {
                    if pantryItems.isEmpty {
                        ContentUnavailableView("No Pantry Items", systemImage: "cabinet", description: Text("Add ingredients manually, from shopping checkoff, or via receipt OCR."))
                    }
                }
            }
            .navigationTitle("Virtual Kitchen")
            .toolbar {
                Button {
                    showingAddItem = true
                } label: {
                    Label("Add", systemImage: "plus")
                }
            }
            .sheet(isPresented: $showingAddItem) {
                AddPantryItemView(settings: settings)
            }
            .sheet(item: $selectedEditItem) { item in
                EditPantryItemView(item: item)
            }
            .alert("Log inventory loss", isPresented: Binding(
                get: { selectedWasteItem != nil },
                set: { shown in
                    if !shown { selectedWasteItem = nil }
                }
            )) {
                TextField("Amount in base unit", text: $wasteAmount)
                    .keyboardType(.decimalPad)

                Picker("Reason", selection: $wasteReason) {
                    ForEach(wasteReasons, id: \.self) { reason in
                        Text(reason.capitalized).tag(reason)
                    }
                }

                Button("Cancel", role: .cancel) {
                    selectedWasteItem = nil
                }

                Button("Save") {
                    guard let item = selectedWasteItem else { return }
                    let amount = Double(wasteAmount) ?? 0
                    guard amount > 0 else { return }
                    viewModel.logWasteLoss(
                        pantryItem: item,
                        amountBaseUnit: amount,
                        reason: wasteReason,
                        modelContext: modelContext
                    )
                    selectedWasteItem = nil
                }
            } message: {
                if let selectedWasteItem {
                    Text("Use base unit \(selectedWasteItem.baseUnit).")
                }
            }
        }
    }

    private func addDepletedItemToShoppingList(_ item: PantryItem) {
        viewModel.addDepletedPantryItemToShoppingList(
            pantryItem: item,
            pantryItems: pantryItems,
            settings: settings
        )

        withAnimation(.easeInOut(duration: 0.2)) {
            recentlyAddedShoppingItemID = item.id
        }

        Task {
            try? await Task.sleep(for: .seconds(1.6))
            guard recentlyAddedShoppingItemID == item.id else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                recentlyAddedShoppingItemID = nil
            }
        }
    }
}

struct EditPantryItemView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    let item: PantryItem

    @State private var name: String
    @State private var quantityBaseUnit: String
    @State private var estimatedShelfLifeDays: Int

    init(item: PantryItem) {
        self.item = item
        _name = State(initialValue: item.name)
        _quantityBaseUnit = State(initialValue: UnitConverter.format(item.quantityBaseUnit))
        _estimatedShelfLifeDays = State(initialValue: item.estimatedShelfLifeDays)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Ingredient", text: $name)
                    .textInputAutocapitalization(.words)

                TextField("Quantity (\(item.baseUnit))", text: $quantityBaseUnit)
                    .keyboardType(.decimalPad)

                Stepper(
                    "Estimated shelf-life: \(estimatedShelfLifeDays) days",
                    value: $estimatedShelfLifeDays,
                    in: 1...730
                )
            }
            .navigationTitle("Edit Pantry Item")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saveChanges()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func saveChanges() {
        item.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        item.canonicalName = IngredientCanonicalizer.canonicalize(name)
        item.storageContext = IngredientCategoryMapper.inferStorageContext(for: item.canonicalName).rawValue
        item.quantityBaseUnit = max(0, Double(quantityBaseUnit) ?? item.quantityBaseUnit)
        item.estimatedShelfLifeDays = estimatedShelfLifeDays
        item.updatedAt = .now
        item.wasteStatus = item.quantityBaseUnit <= 0 ? PantryWasteStatus.consumed.rawValue : PantryWasteStatus.active.rawValue

        try? modelContext.save()
        dismiss()
    }
}

struct AddPantryItemView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @Query private var pantryItems: [PantryItem]

    let settings: AppSettings

    @State private var name = ""
    @State private var quantity = "1"
    @State private var unit = "count"
    @State private var isSaving = false

    private let commonUnits = ["count", "g", "kg", "oz", "lb", "ml", "l", "cup", "tbsp", "tsp"]

    var body: some View {
        NavigationStack {
            Form {
                TextField("Ingredient", text: $name)
                    .textInputAutocapitalization(.words)

                TextField("Quantity", text: $quantity)
                    .keyboardType(.decimalPad)

                Picker("Unit", selection: $unit) {
                    ForEach(commonUnits, id: \.self) { unit in
                        Text(unit).tag(unit)
                    }
                }
            }
            .navigationTitle("Add Pantry Item")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? "Saving..." : "Save") {
                        Task { await saveItem() }
                    }
                    .disabled(isSaving || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func saveItem() async {
        isSaving = true
        defer { isSaving = false }

        let canonical = IngredientCanonicalizer.canonicalize(name)
        let qty = Double(quantity) ?? 1
        let conversion = UnitConverter.toBaseUnit(quantity: qty, from: unit)
        let inferredStorageContext = IngredientCategoryMapper.inferStorageContext(for: canonical)
        let shelfLife = await viewModel.estimateShelfLifeDays(
            ingredientName: canonical,
            storageContext: inferredStorageContext
        )

        let item = PantryMath.upsertPantryItem(
            pantry: pantryItems,
            canonicalName: canonical,
            displayName: name.trimmingCharacters(in: .whitespacesAndNewlines),
            qtyBaseUnit: conversion.quantity,
            baseUnit: conversion.baseUnit,
            source: .manual,
            displayPreference: settings.unitPreferenceEnum,
            estimatedShelfLifeDays: shelfLife
        )

        item.storageContext = inferredStorageContext.rawValue
        if item.modelContext == nil {
            modelContext.insert(item)
        }

        try? modelContext.save()
        dismiss()
    }
}
