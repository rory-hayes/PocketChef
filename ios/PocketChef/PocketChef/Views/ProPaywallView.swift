import SwiftUI

struct ProPaywallView: View {
    @EnvironmentObject private var viewModel: AppViewModel

    let context: PaywallContext
    let settings: AppSettings

    private var annualProduct: SubscriptionProduct? {
        viewModel.subscriptionProducts.first { $0.id == PocketChefSubscriptionProduct.proAnnualTrial7d.rawValue }
    }

    private var monthlyProduct: SubscriptionProduct? {
        viewModel.subscriptionProducts.first { $0.id == PocketChefSubscriptionProduct.proMonthly.rawValue }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                PocketChefBackground()

                ScrollView {
                    VStack(spacing: 14) {
                        PocketChefCard {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(spacing: 10) {
                                    Image(systemName: "crown.fill")
                                        .font(.system(size: 26))
                                        .foregroundStyle(PocketChefPalette.secondary)
                                    Text("PocketChef Pro")
                                        .font(.title2.weight(.bold))
                                        .fontDesign(.rounded)
                                }

                                Text(context.message)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        PocketChefCard {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Free")
                                    .font(.headline.weight(.bold))
                                featureRow("Pantry tracking")
                                featureRow("Basic macro dashboard")
                                featureRow("Limited AI usage caps")
                            }
                        }

                        PocketChefCard {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Pro")
                                    .font(.headline.weight(.bold))
                                featureRow("Weekly planner auto-generation")
                                featureRow("AI recipe generation")
                                featureRow("AI food logging (text/photo/menu)")
                                featureRow("Shopping automation + insights + notifications")
                            }
                        }

                        PocketChefCard {
                            VStack(alignment: .leading, spacing: 10) {
                                if let annualProduct {
                                    Button {
                                        Task {
                                            await viewModel.purchaseSubscription(
                                                productID: annualProduct.id,
                                                settings: settings
                                            )
                                        }
                                    } label: {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text("Start 7-day trial")
                                                .font(.headline.weight(.semibold))
                                            Text("Then \(annualProduct.displayPrice) • Pro Annual")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                    .buttonStyle(PocketChefPrimaryButtonStyle())
                                    .disabled(viewModel.isPurchasingSubscription)
                                } else {
                                    fallbackPurchaseButton(
                                        title: "Start 7-day trial",
                                        subtitle: "Then $39.99/year • Pro Annual",
                                        productID: PocketChefSubscriptionProduct.proAnnualTrial7d.rawValue
                                    )
                                }

                                if let monthlyProduct {
                                    Button {
                                        Task {
                                            await viewModel.purchaseSubscription(
                                                productID: monthlyProduct.id,
                                                settings: settings
                                            )
                                        }
                                    } label: {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text("Go Pro Monthly")
                                                .font(.headline.weight(.semibold))
                                            Text("\(monthlyProduct.displayPrice) • Cancel anytime")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                    .buttonStyle(PocketChefSecondaryButtonStyle())
                                    .disabled(viewModel.isPurchasingSubscription)
                                } else {
                                    fallbackPurchaseButton(
                                        title: "Go Pro Monthly",
                                        subtitle: "$5.99/month • Cancel anytime",
                                        productID: PocketChefSubscriptionProduct.proMonthly.rawValue
                                    )
                                }

                                Button("Restore Purchases") {
                                    Task {
                                        await viewModel.restoreSubscriptions(settings: settings)
                                    }
                                }
                                .buttonStyle(PocketChefSecondaryButtonStyle())
                                .disabled(viewModel.isPurchasingSubscription)
                            }
                        }

                        Button("Continue with Free") {
                            viewModel.dismissPaywall()
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                    }
                    .padding(PocketChefLayout.screenHorizontalPadding)
                    .padding(.vertical, 8)
                }
            }
            .navigationTitle("Upgrade")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close") {
                        viewModel.dismissPaywall()
                    }
                }
            }
            .task {
                await viewModel.loadPaywallProducts()
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    @ViewBuilder
    private func fallbackPurchaseButton(title: String, subtitle: String, productID: String) -> some View {
        Button {
            Task {
                await viewModel.purchaseSubscription(productID: productID, settings: settings)
            }
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline.weight(.semibold))
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .modifier(FallbackPurchaseButtonStyleModifier(isPrimary: productID == PocketChefSubscriptionProduct.proAnnualTrial7d.rawValue))
        .disabled(viewModel.isPurchasingSubscription)
    }

    @ViewBuilder
    private func featureRow(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(PocketChefPalette.primary)
                .font(.caption.weight(.bold))
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.primary)
        }
    }
}

private struct FallbackPurchaseButtonStyleModifier: ViewModifier {
    let isPrimary: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if isPrimary {
            content.buttonStyle(PocketChefPrimaryButtonStyle())
        } else {
            content.buttonStyle(PocketChefSecondaryButtonStyle())
        }
    }
}
