import Foundation

struct NutritionLookupRequest: Codable {
    struct IngredientInput: Codable {
        var name: String
        var quantity: Double?
        var unit: String?
    }

    var ingredients: [IngredientInput]
}

struct NutritionLookupResponse: Codable {
    struct IngredientMatch: Codable {
        var inputName: String
        var canonicalName: String
        var quantityBaseUnit: Double?
        var baseUnit: String?
        var macros: MacroBreakdown
    }

    var matches: [IngredientMatch]
}

struct ShelfLifeEstimateRequest: Codable {
    var ingredientName: String
    var storageContext: String
}

struct ShelfLifeEstimateResponse: Codable {
    var estimatedShelfLifeDays: Int
    var confidence: Double
}

struct RecipeGenerateRequest: Codable {
    var macroGoal: MacroBreakdown
    var dietFilters: [String]
    var pantrySnapshot: [PantrySnapshotItem]
    var mealSlot: String
    var excludedIngredients: [String]
    var preferredIngredients: [String] = []

    struct PantrySnapshotItem: Codable {
        var canonicalName: String
        var quantityBaseUnit: Double
        var baseUnit: String
        var daysInKitchen: Int
        var estimatedShelfLifeDays: Int
    }
}

struct RecipeGenerateResponse: Codable {
    var recipes: [Recipe]
}

struct WeeklyPlanRequest: Codable {
    var weekStartDateISO: String
    var mealSlots: [String]
    var pantrySnapshot: [RecipeGenerateRequest.PantrySnapshotItem]
    var macroGoals: MacroBreakdown
    var preferences: Preferences

    struct Preferences: Codable {
        var dietFilters: [String]
        var dislikedIngredients: [String]
        var preferredIngredients: [String] = []
        var tolerancePercent: Int
    }
}

struct WeeklyPlannedMealPayload: Codable {
    var id: String
    var slot: String
    var recipe: Recipe
    var servingMultiplier: Double
}

struct WeeklyPlanDayPayload: Codable {
    var id: String
    var date: String
    var meals: [WeeklyPlannedMealPayload]
}

struct WeeklyPlanPayload: Codable {
    var weekStartDate: String
    var days: [WeeklyPlanDayPayload]
}

struct WeeklyPlanResponse: Codable {
    var week: WeeklyPlanPayload
    var shoppingList: [ShoppingListItem]
}

struct ReceiptNormalizeRequest: Codable {
    var lines: [String]
}

struct ReceiptNormalizeResponse: Codable {
    struct ParsedLine: Codable, Identifiable {
        var id: UUID = UUID()
        var name: String
        var canonicalName: String
        var quantity: Double
        var unit: String
        var confidence: Double
        var needsReview: Bool
    }

    var items: [ParsedLine]
}

struct IntakeEstimateRequest: Codable {
    var description: String
    var imageBase64: String?
}

struct IntakeEstimateResponse: Codable {
    var title: String
    var macros: MacroBreakdown
    var confidence: Double
    var notes: String?
}

struct MenuRecommendRequest: Codable {
    var menuText: String?
    var menuImageBase64: String?
    var macroGoal: MacroBreakdown
    var consumedToday: MacroBreakdown
    var dietFilters: [String]
    var excludedIngredients: [String]
}

struct MenuRecommendResponse: Codable, Hashable {
    var recommendedMealName: String
    var estimatedMacros: MacroBreakdown
    var fitScore: Double
    var rationale: String
    var alternatives: [String]
    var remainingTarget: MacroBreakdown
    var remainingAfterRecommendation: MacroBreakdown
    var notes: String?
}

struct BarcodeLookupRequest: Codable {
    var barcode: String
}

struct BarcodeLookupResponse: Codable {
    struct BarcodeItem: Codable {
        var barcode: String
        var name: String
        var canonicalName: String
        var brandName: String?
        var quantityBaseUnit: Double
        var baseUnit: String
        var macros: MacroBreakdown
        var servingDescription: String?
        var source: String
    }

    var barcode: String
    var found: Bool
    var item: BarcodeItem?
}

enum APIClientError: Error {
    case invalidBaseURL
    case badResponse
}

final class APIClient {
    private let baseURL: URL
    private let session: URLSession
    private let appCheckTokenProvider: AppCheckTokenProviding?

    init(
        baseURLString: String,
        session: URLSession = .shared,
        appCheckTokenProvider: AppCheckTokenProviding? = nil
    ) throws {
        guard let url = URL(string: baseURLString) else {
            throw APIClientError.invalidBaseURL
        }
        self.baseURL = url
        self.session = session
        self.appCheckTokenProvider = appCheckTokenProvider
    }

    func lookupNutrition(_ request: NutritionLookupRequest) async throws -> NutritionLookupResponse {
        try await post(path: "v1/nutrition/lookup", body: request)
    }

    func estimateShelfLife(_ request: ShelfLifeEstimateRequest) async throws -> ShelfLifeEstimateResponse {
        try await post(path: "v1/shelf-life/estimate", body: request)
    }

    func generateRecipes(_ request: RecipeGenerateRequest) async throws -> RecipeGenerateResponse {
        try await post(path: "v1/recipes/generate", body: request)
    }

    func generateWeeklyPlan(_ request: WeeklyPlanRequest) async throws -> WeeklyPlanResponse {
        try await post(path: "v1/plan/weekly", body: request)
    }

    func normalizeReceipt(_ request: ReceiptNormalizeRequest) async throws -> ReceiptNormalizeResponse {
        try await post(path: "v1/receipt/normalize", body: request)
    }

    func estimateIntake(_ request: IntakeEstimateRequest) async throws -> IntakeEstimateResponse {
        try await post(path: "v1/intake/estimate", body: request)
    }

    func recommendMenuMeal(_ request: MenuRecommendRequest) async throws -> MenuRecommendResponse {
        try await post(path: "v1/menu/recommend", body: request)
    }

    func lookupBarcode(_ request: BarcodeLookupRequest) async throws -> BarcodeLookupResponse {
        try await post(path: "v1/barcode/lookup", body: request)
    }

    private func post<Request: Encodable, Response: Decodable>(path: String, body: Request) async throws -> Response {
        let endpoint = baseURL.appendingPathComponent(path)
        var urlRequest = URLRequest(url: endpoint)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let appCheckToken = await appCheckTokenProvider?.currentToken() {
            urlRequest.setValue(appCheckToken, forHTTPHeaderField: "X-Firebase-AppCheck")
        }
        // Keep fallback UX responsive when backend is unavailable in local/dev runs.
        urlRequest.timeoutInterval = 5
        urlRequest.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await session.data(for: urlRequest)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw APIClientError.badResponse
        }

        return try JSONDecoder().decode(Response.self, from: data)
    }
}
