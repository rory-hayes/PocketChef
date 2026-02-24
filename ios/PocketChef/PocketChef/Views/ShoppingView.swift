import SwiftUI
import SwiftData
import PhotosUI

struct ShoppingView: View {
    @EnvironmentObject private var viewModel: AppViewModel
    @Environment(\.modelContext) private var modelContext

    let settings: AppSettings
    let pantryItems: [PantryItem]

    @State private var selectedPhoto: PhotosPickerItem?
    @State private var showingReceiptConfirm = false
    @State private var hasInjectedUITestReceiptCandidates = false

    var body: some View {
        NavigationStack {
            ZStack {
                PocketChefBackground()

                VStack(spacing: 12) {
                    PocketChefCard {
                        VStack(spacing: 12) {
                            PhotosPicker(selection: $selectedPhoto, matching: .images) {
                                Label("Import Receipt (OCR)", systemImage: "doc.text.viewfinder")
                                    .frame(maxWidth: .infinity, alignment: .center)
                            }
                            .buttonStyle(PocketChefPrimaryButtonStyle())

                            Button {
                                viewModel.finishShop(
                                    pantryItems: pantryItems,
                                    settings: settings,
                                    modelContext: modelContext
                                )
                            } label: {
                                Text("Finish Shop (\(stagedShoppingCount))")
                                    .frame(maxWidth: .infinity, alignment: .center)
                            }
                            .buttonStyle(PocketChefSecondaryButtonStyle())
                            .disabled(stagedShoppingCount == 0)
                            .accessibilityIdentifier("FinishShopButton")
                        }
                    }
                    .padding(.horizontal, PocketChefLayout.screenHorizontalPadding)

                    if shouldInjectReceiptCandidatesForUITests {
                        Text("Pantry count: \(pantryItems.count)")
                            .font(.caption2)
                            .accessibilityIdentifier("UITestPantryCount")
                            .accessibilityLabel("UITestPantryCount \(pantryItems.count)")
                    }

                    List {
                        ForEach(groupedShopping, id: \.category) { group in
                            Section(group.category) {
                                ForEach(group.items) { item in
                                    let isStaged = viewModel.isShoppingItemStaged(item.ingredientKey)
                                    Button {
                                        viewModel.setShoppingItemStaged(item.ingredientKey, staged: !isStaged)
                                    } label: {
                                        HStack {
                                            Image(systemName: isStaged ? "checkmark.circle.fill" : "circle")
                                                .foregroundStyle(isStaged ? .green : .secondary)

                                            VStack(alignment: .leading) {
                                                Text(item.displayName)
                                                    .foregroundStyle(.primary)
                                                Text(item.displayQty)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }

                                            Spacer()
                                        }
                                    }
                                    .padding(.vertical, 6)
                                }
                                .listRowBackground(PocketChefPalette.cardFill)
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                    .scrollContentBackground(.hidden)
                    .overlay {
                        if viewModel.shoppingList.isEmpty {
                            ContentUnavailableView("Shopping List Clear", systemImage: "cart", description: Text("Generate a weekly plan to create missing-item checklists."))
                        }
                    }
                }
            }
            .navigationTitle("Shopping")
        }
        .onAppear {
            injectReceiptCandidatesForUITestsIfNeeded()
        }
        .onChange(of: selectedPhoto) { _, newPhoto in
            guard let newPhoto else { return }
            Task {
                if let data = try? await newPhoto.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    await viewModel.parseReceipt(from: image)
                    showingReceiptConfirm = !viewModel.receiptCandidates.isEmpty
                }
            }
        }
        .sheet(isPresented: $showingReceiptConfirm) {
            NavigationStack {
                List {
                    ForEach(Array(viewModel.receiptCandidates.enumerated()), id: \.element.id) { index, candidate in
                        VStack(alignment: .leading, spacing: 8) {
                            Toggle(isOn: Binding(
                                get: { viewModel.receiptCandidates[index].selected },
                                set: { viewModel.receiptCandidates[index].selected = $0 }
                            )) {
                                VStack(alignment: .leading) {
                                    Text(candidate.name)
                                    Text("Confidence: \(Int(candidate.confidence * 100))%")
                                        .font(.caption)
                                        .foregroundStyle(candidate.needsReview ? .orange : .secondary)
                                }
                            }

                            HStack {
                                TextField("Qty", value: Binding(
                                    get: { viewModel.receiptCandidates[index].quantity },
                                    set: { viewModel.receiptCandidates[index].quantity = $0 }
                                ), format: .number)
                                .keyboardType(.decimalPad)

                                TextField("Unit", text: Binding(
                                    get: { viewModel.receiptCandidates[index].unit },
                                    set: { viewModel.receiptCandidates[index].unit = $0 }
                                ))
                            }
                            .textFieldStyle(.roundedBorder)
                        }
                    }
                }
                .navigationTitle("Confirm Receipt Items")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") {
                            viewModel.receiptCandidates = []
                            showingReceiptConfirm = false
                        }
                    }

                    ToolbarItem(placement: .confirmationAction) {
                        Button("Add to Pantry") {
                            viewModel.confirmReceiptItems(
                                pantryItems: pantryItems,
                                settings: settings,
                                modelContext: modelContext
                            )
                            showingReceiptConfirm = false
                        }
                    }
                }
            }
        }
    }

    private var shouldInjectReceiptCandidatesForUITests: Bool {
        ProcessInfo.processInfo.arguments.contains("--uitest-receipt-sheet")
    }

    private func injectReceiptCandidatesForUITestsIfNeeded() {
        guard shouldInjectReceiptCandidatesForUITests, !hasInjectedUITestReceiptCandidates else {
            return
        }
        hasInjectedUITestReceiptCandidates = true

        if viewModel.receiptCandidates.isEmpty {
            viewModel.receiptCandidates = [
                EditableReceiptCandidate(
                    name: "Milk",
                    canonicalName: "milk",
                    quantity: 2,
                    unit: "count",
                    confidence: 0.85,
                    needsReview: false,
                    selected: true
                ),
                EditableReceiptCandidate(
                    name: "Banana",
                    canonicalName: "banana",
                    quantity: 6,
                    unit: "count",
                    confidence: 0.4,
                    needsReview: true,
                    selected: true
                ),
            ]
        }
        showingReceiptConfirm = true
    }

    private var groupedShopping: [(category: String, items: [ShoppingListItem])] {
        let grouped = Dictionary(grouping: viewModel.shoppingList) { $0.category }
        return grouped
            .map { key, value in
                (category: key, items: value.sorted {
                    $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
                })
            }
            .sorted { $0.category.localizedCaseInsensitiveCompare($1.category) == .orderedAscending }
    }

    private var stagedShoppingCount: Int {
        let validKeys = Set(viewModel.shoppingList.map(\.ingredientKey))
        return viewModel.stagedShoppingSelections.intersection(validKeys).count
    }
}
