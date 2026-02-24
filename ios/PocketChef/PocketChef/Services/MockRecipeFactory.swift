import Foundation

enum MockRecipeFactory {
    static func fallbackRecipes(for slot: MealSlot) -> [Recipe] {
        switch slot {
        case .breakfast:
            return [
                Recipe(
                    id: "b1",
                    title: "Greek Yogurt Berry Bowl",
                    mealSlot: .breakfast,
                    baseServings: 1,
                    ingredients: [
                        RecipeIngredient(name: "Greek Yogurt", canonicalName: "greek yogurt", quantityBaseUnit: 200, baseUnit: "g"),
                        RecipeIngredient(name: "Mixed Berries", canonicalName: "mixed berries", quantityBaseUnit: 120, baseUnit: "g"),
                        RecipeIngredient(name: "Oats", canonicalName: "oats", quantityBaseUnit: 40, baseUnit: "g")
                    ],
                    macrosPerServing: MacroBreakdown(proteinG: 30, carbsG: 45, fatG: 8, calories: 380),
                    instructions: ["Layer yogurt, berries, and oats.", "Serve chilled."],
                    dietTags: ["high-protein", "gluten-free", "celiac-friendly", "diabetic-friendly"]
                ),
                Recipe(
                    id: "b2",
                    title: "Egg White Veggie Scramble",
                    mealSlot: .breakfast,
                    baseServings: 1,
                    ingredients: [
                        RecipeIngredient(name: "Egg Whites", canonicalName: "egg whites", quantityBaseUnit: 180, baseUnit: "g"),
                        RecipeIngredient(name: "Spinach", canonicalName: "spinach", quantityBaseUnit: 80, baseUnit: "g"),
                        RecipeIngredient(name: "Bell Pepper", canonicalName: "bell pepper", quantityBaseUnit: 70, baseUnit: "g")
                    ],
                    macrosPerServing: MacroBreakdown(proteinG: 28, carbsG: 10, fatG: 4, calories: 200),
                    instructions: ["Saute vegetables.", "Add egg whites and scramble until set."],
                    dietTags: ["high-protein", "gluten-free", "celiac-friendly", "diabetic-friendly"]
                ),
                Recipe(
                    id: "b3",
                    title: "Overnight Protein Oats",
                    mealSlot: .breakfast,
                    baseServings: 1,
                    ingredients: [
                        RecipeIngredient(name: "Greek Yogurt", canonicalName: "greek yogurt", quantityBaseUnit: 170, baseUnit: "g"),
                        RecipeIngredient(name: "Rolled Oats", canonicalName: "oats", quantityBaseUnit: 45, baseUnit: "g"),
                        RecipeIngredient(name: "Chia Seeds", canonicalName: "chia seeds", quantityBaseUnit: 12, baseUnit: "g")
                    ],
                    macrosPerServing: MacroBreakdown(proteinG: 27, carbsG: 38, fatG: 10, calories: 350),
                    instructions: ["Stir all ingredients in a jar.", "Refrigerate overnight and serve cold."],
                    dietTags: ["high-protein", "vegetarian", "gluten-free", "celiac-friendly", "diabetic-friendly"]
                ),
                Recipe(
                    id: "b4",
                    title: "Cottage Cheese Apple Crunch",
                    mealSlot: .breakfast,
                    baseServings: 1,
                    ingredients: [
                        RecipeIngredient(name: "Cottage Cheese", canonicalName: "cottage cheese", quantityBaseUnit: 180, baseUnit: "g"),
                        RecipeIngredient(name: "Apple", canonicalName: "apple", quantityBaseUnit: 120, baseUnit: "g"),
                        RecipeIngredient(name: "Walnuts", canonicalName: "walnuts", quantityBaseUnit: 10, baseUnit: "g")
                    ],
                    macrosPerServing: MacroBreakdown(proteinG: 24, carbsG: 24, fatG: 9, calories: 270),
                    instructions: ["Top cottage cheese with diced apple and chopped walnuts."],
                    dietTags: ["high-protein", "vegetarian", "gluten-free", "celiac-friendly", "diabetic-friendly"]
                ),
                Recipe(
                    id: "b5",
                    title: "Salmon Avocado Egg Plate",
                    mealSlot: .breakfast,
                    baseServings: 1,
                    ingredients: [
                        RecipeIngredient(name: "Smoked Salmon", canonicalName: "smoked salmon", quantityBaseUnit: 70, baseUnit: "g"),
                        RecipeIngredient(name: "Eggs", canonicalName: "eggs", quantityBaseUnit: 2, baseUnit: "count"),
                        RecipeIngredient(name: "Avocado", canonicalName: "avocado", quantityBaseUnit: 70, baseUnit: "g")
                    ],
                    macrosPerServing: MacroBreakdown(proteinG: 30, carbsG: 8, fatG: 22, calories: 360),
                    instructions: ["Cook eggs to preference.", "Serve with salmon and sliced avocado."],
                    dietTags: ["high-protein", "pescatarian", "gluten-free", "celiac-friendly", "diabetic-friendly"]
                ),
                Recipe(
                    id: "b6",
                    title: "Tofu Veggie Breakfast Bowl",
                    mealSlot: .breakfast,
                    baseServings: 1,
                    ingredients: [
                        RecipeIngredient(name: "Firm Tofu", canonicalName: "tofu", quantityBaseUnit: 150, baseUnit: "g"),
                        RecipeIngredient(name: "Spinach", canonicalName: "spinach", quantityBaseUnit: 70, baseUnit: "g"),
                        RecipeIngredient(name: "Mushrooms", canonicalName: "mushrooms", quantityBaseUnit: 80, baseUnit: "g"),
                        RecipeIngredient(name: "Olive Oil", canonicalName: "olive oil", quantityBaseUnit: 5, baseUnit: "ml")
                    ],
                    macrosPerServing: MacroBreakdown(proteinG: 22, carbsG: 14, fatG: 12, calories: 250),
                    instructions: ["Pan-sear tofu until golden.", "Add vegetables and cook until tender."],
                    dietTags: ["vegan", "gluten-free", "celiac-friendly", "diabetic-friendly"]
                )
            ]
        case .lunch:
            return [
                Recipe(
                    id: "l1",
                    title: "Chicken Quinoa Bowl",
                    mealSlot: .lunch,
                    baseServings: 1,
                    ingredients: [
                        RecipeIngredient(name: "Chicken Breast", canonicalName: "chicken breast", quantityBaseUnit: 180, baseUnit: "g"),
                        RecipeIngredient(name: "Cooked Quinoa", canonicalName: "quinoa", quantityBaseUnit: 140, baseUnit: "g"),
                        RecipeIngredient(name: "Bell Pepper", canonicalName: "bell pepper", quantityBaseUnit: 90, baseUnit: "g")
                    ],
                    macrosPerServing: MacroBreakdown(proteinG: 48, carbsG: 40, fatG: 10, calories: 470),
                    instructions: ["Cook chicken and quinoa.", "Combine with chopped peppers."],
                    dietTags: ["gluten-free", "celiac-friendly", "diabetic-friendly"]
                ),
                Recipe(
                    id: "l2",
                    title: "Turkey Sweet Potato Bowl",
                    mealSlot: .lunch,
                    baseServings: 1,
                    ingredients: [
                        RecipeIngredient(name: "Ground Turkey", canonicalName: "ground turkey", quantityBaseUnit: 170, baseUnit: "g"),
                        RecipeIngredient(name: "Sweet Potato", canonicalName: "sweet potato", quantityBaseUnit: 180, baseUnit: "g"),
                        RecipeIngredient(name: "Spinach", canonicalName: "spinach", quantityBaseUnit: 70, baseUnit: "g")
                    ],
                    macrosPerServing: MacroBreakdown(proteinG: 42, carbsG: 38, fatG: 11, calories: 450),
                    instructions: ["Brown turkey.", "Roast sweet potato and assemble bowl with spinach."],
                    dietTags: ["high-protein", "gluten-free", "celiac-friendly", "diabetic-friendly"]
                ),
                Recipe(
                    id: "l3",
                    title: "Tuna Chickpea Salad Bowl",
                    mealSlot: .lunch,
                    baseServings: 1,
                    ingredients: [
                        RecipeIngredient(name: "Tuna", canonicalName: "tuna", quantityBaseUnit: 150, baseUnit: "g"),
                        RecipeIngredient(name: "Chickpeas", canonicalName: "chickpeas", quantityBaseUnit: 90, baseUnit: "g"),
                        RecipeIngredient(name: "Cucumber", canonicalName: "cucumber", quantityBaseUnit: 100, baseUnit: "g"),
                        RecipeIngredient(name: "Olive Oil", canonicalName: "olive oil", quantityBaseUnit: 10, baseUnit: "ml")
                    ],
                    macrosPerServing: MacroBreakdown(proteinG: 42, carbsG: 24, fatG: 12, calories: 380),
                    instructions: ["Mix tuna, chickpeas, and cucumber.", "Dress with olive oil and lemon."],
                    dietTags: ["high-protein", "pescatarian", "gluten-free", "celiac-friendly", "diabetic-friendly"]
                ),
                Recipe(
                    id: "l4",
                    title: "Beef Broccoli Brown Rice",
                    mealSlot: .lunch,
                    baseServings: 1,
                    ingredients: [
                        RecipeIngredient(name: "Lean Ground Beef", canonicalName: "ground beef", quantityBaseUnit: 150, baseUnit: "g"),
                        RecipeIngredient(name: "Broccoli", canonicalName: "broccoli", quantityBaseUnit: 140, baseUnit: "g"),
                        RecipeIngredient(name: "Cooked Brown Rice", canonicalName: "brown rice", quantityBaseUnit: 130, baseUnit: "g")
                    ],
                    macrosPerServing: MacroBreakdown(proteinG: 40, carbsG: 34, fatG: 14, calories: 430),
                    instructions: ["Brown beef in skillet.", "Add broccoli and serve over rice."],
                    dietTags: ["high-protein", "gluten-free", "celiac-friendly", "diabetic-friendly"]
                ),
                Recipe(
                    id: "l5",
                    title: "Shrimp Avocado Lime Bowl",
                    mealSlot: .lunch,
                    baseServings: 1,
                    ingredients: [
                        RecipeIngredient(name: "Shrimp", canonicalName: "shrimp", quantityBaseUnit: 170, baseUnit: "g"),
                        RecipeIngredient(name: "Avocado", canonicalName: "avocado", quantityBaseUnit: 80, baseUnit: "g"),
                        RecipeIngredient(name: "Corn", canonicalName: "corn", quantityBaseUnit: 80, baseUnit: "g"),
                        RecipeIngredient(name: "Romaine", canonicalName: "romaine", quantityBaseUnit: 90, baseUnit: "g")
                    ],
                    macrosPerServing: MacroBreakdown(proteinG: 38, carbsG: 22, fatG: 15, calories: 390),
                    instructions: ["Saute shrimp with lime juice.", "Serve over lettuce with avocado and corn."],
                    dietTags: ["high-protein", "pescatarian", "gluten-free", "celiac-friendly", "diabetic-friendly"]
                ),
                Recipe(
                    id: "l6",
                    title: "Tofu Quinoa Power Bowl",
                    mealSlot: .lunch,
                    baseServings: 1,
                    ingredients: [
                        RecipeIngredient(name: "Firm Tofu", canonicalName: "tofu", quantityBaseUnit: 180, baseUnit: "g"),
                        RecipeIngredient(name: "Cooked Quinoa", canonicalName: "quinoa", quantityBaseUnit: 130, baseUnit: "g"),
                        RecipeIngredient(name: "Spinach", canonicalName: "spinach", quantityBaseUnit: 80, baseUnit: "g"),
                        RecipeIngredient(name: "Pumpkin Seeds", canonicalName: "pumpkin seeds", quantityBaseUnit: 15, baseUnit: "g")
                    ],
                    macrosPerServing: MacroBreakdown(proteinG: 31, carbsG: 32, fatG: 16, calories: 430),
                    instructions: ["Crisp tofu in a pan.", "Assemble with quinoa, spinach, and pumpkin seeds."],
                    dietTags: ["vegan", "gluten-free", "celiac-friendly", "diabetic-friendly"]
                )
            ]
        case .dinner:
            return [
                Recipe(
                    id: "d1",
                    title: "Salmon Rice Plate",
                    mealSlot: .dinner,
                    baseServings: 1,
                    ingredients: [
                        RecipeIngredient(name: "Salmon", canonicalName: "salmon", quantityBaseUnit: 170, baseUnit: "g"),
                        RecipeIngredient(name: "Cooked Rice", canonicalName: "rice", quantityBaseUnit: 180, baseUnit: "g"),
                        RecipeIngredient(name: "Broccoli", canonicalName: "broccoli", quantityBaseUnit: 120, baseUnit: "g")
                    ],
                    macrosPerServing: MacroBreakdown(proteinG: 42, carbsG: 42, fatG: 16, calories: 520),
                    instructions: ["Bake salmon.", "Serve with rice and steamed broccoli."],
                    dietTags: ["pescatarian", "gluten-free", "celiac-friendly", "diabetic-friendly"]
                ),
                Recipe(
                    id: "d2",
                    title: "Lean Beef Pasta",
                    mealSlot: .dinner,
                    baseServings: 1,
                    ingredients: [
                        RecipeIngredient(name: "Lean Ground Beef", canonicalName: "ground beef", quantityBaseUnit: 160, baseUnit: "g"),
                        RecipeIngredient(name: "Whole Wheat Pasta", canonicalName: "pasta", quantityBaseUnit: 170, baseUnit: "g"),
                        RecipeIngredient(name: "Tomato Sauce", canonicalName: "tomato sauce", quantityBaseUnit: 120, baseUnit: "g")
                    ],
                    macrosPerServing: MacroBreakdown(proteinG: 39, carbsG: 52, fatG: 14, calories: 540),
                    instructions: ["Cook pasta.", "Brown beef and simmer with sauce, then combine."],
                    dietTags: ["high-protein"]
                ),
                Recipe(
                    id: "d3",
                    title: "Herb Chicken Veg Plate",
                    mealSlot: .dinner,
                    baseServings: 1,
                    ingredients: [
                        RecipeIngredient(name: "Chicken Breast", canonicalName: "chicken breast", quantityBaseUnit: 180, baseUnit: "g"),
                        RecipeIngredient(name: "Zucchini", canonicalName: "zucchini", quantityBaseUnit: 160, baseUnit: "g"),
                        RecipeIngredient(name: "Carrots", canonicalName: "carrots", quantityBaseUnit: 120, baseUnit: "g"),
                        RecipeIngredient(name: "Olive Oil", canonicalName: "olive oil", quantityBaseUnit: 8, baseUnit: "ml")
                    ],
                    macrosPerServing: MacroBreakdown(proteinG: 50, carbsG: 20, fatG: 12, calories: 390),
                    instructions: ["Season and roast chicken.", "Saute vegetables in olive oil and plate together."],
                    dietTags: ["high-protein", "gluten-free", "celiac-friendly", "diabetic-friendly"]
                ),
                Recipe(
                    id: "d4",
                    title: "Garlic Shrimp Quinoa Skillet",
                    mealSlot: .dinner,
                    baseServings: 1,
                    ingredients: [
                        RecipeIngredient(name: "Shrimp", canonicalName: "shrimp", quantityBaseUnit: 180, baseUnit: "g"),
                        RecipeIngredient(name: "Cooked Quinoa", canonicalName: "quinoa", quantityBaseUnit: 140, baseUnit: "g"),
                        RecipeIngredient(name: "Asparagus", canonicalName: "asparagus", quantityBaseUnit: 130, baseUnit: "g"),
                        RecipeIngredient(name: "Olive Oil", canonicalName: "olive oil", quantityBaseUnit: 8, baseUnit: "ml")
                    ],
                    macrosPerServing: MacroBreakdown(proteinG: 42, carbsG: 34, fatG: 11, calories: 410),
                    instructions: ["Cook shrimp with garlic in olive oil.", "Add quinoa and asparagus and warm through."],
                    dietTags: ["high-protein", "pescatarian", "gluten-free", "celiac-friendly", "diabetic-friendly"]
                ),
                Recipe(
                    id: "d5",
                    title: "Turkey Zucchini Skillet",
                    mealSlot: .dinner,
                    baseServings: 1,
                    ingredients: [
                        RecipeIngredient(name: "Ground Turkey", canonicalName: "ground turkey", quantityBaseUnit: 180, baseUnit: "g"),
                        RecipeIngredient(name: "Zucchini", canonicalName: "zucchini", quantityBaseUnit: 180, baseUnit: "g"),
                        RecipeIngredient(name: "Tomato Sauce", canonicalName: "tomato sauce", quantityBaseUnit: 120, baseUnit: "g"),
                        RecipeIngredient(name: "Cooked Rice", canonicalName: "rice", quantityBaseUnit: 100, baseUnit: "g")
                    ],
                    macrosPerServing: MacroBreakdown(proteinG: 45, carbsG: 30, fatG: 12, calories: 430),
                    instructions: ["Brown turkey and zucchini.", "Stir in tomato sauce and serve with rice."],
                    dietTags: ["high-protein", "gluten-free", "celiac-friendly", "diabetic-friendly"]
                ),
                Recipe(
                    id: "d6",
                    title: "Cod Potato Greens Plate",
                    mealSlot: .dinner,
                    baseServings: 1,
                    ingredients: [
                        RecipeIngredient(name: "Cod", canonicalName: "cod", quantityBaseUnit: 190, baseUnit: "g"),
                        RecipeIngredient(name: "Baby Potatoes", canonicalName: "potatoes", quantityBaseUnit: 160, baseUnit: "g"),
                        RecipeIngredient(name: "Kale", canonicalName: "kale", quantityBaseUnit: 120, baseUnit: "g"),
                        RecipeIngredient(name: "Olive Oil", canonicalName: "olive oil", quantityBaseUnit: 8, baseUnit: "ml")
                    ],
                    macrosPerServing: MacroBreakdown(proteinG: 44, carbsG: 29, fatG: 10, calories: 400),
                    instructions: ["Roast potatoes until crisp.", "Pan-sear cod and saute kale with olive oil."],
                    dietTags: ["high-protein", "pescatarian", "gluten-free", "celiac-friendly", "diabetic-friendly"]
                )
            ]
        case .snack:
            return [
                Recipe(
                    id: "s1",
                    title: "Protein Banana Shake",
                    mealSlot: .snack,
                    baseServings: 1,
                    ingredients: [
                        RecipeIngredient(name: "Banana", canonicalName: "banana", quantityBaseUnit: 120, baseUnit: "g"),
                        RecipeIngredient(name: "Milk", canonicalName: "milk", quantityBaseUnit: 240, baseUnit: "ml"),
                        RecipeIngredient(name: "Protein Powder", canonicalName: "protein powder", quantityBaseUnit: 35, baseUnit: "g")
                    ],
                    macrosPerServing: MacroBreakdown(proteinG: 28, carbsG: 32, fatG: 6, calories: 300),
                    instructions: ["Blend all ingredients until smooth."],
                    dietTags: ["high-protein", "gluten-free", "celiac-friendly", "diabetic-friendly"]
                ),
                Recipe(
                    id: "s2",
                    title: "Cottage Cheese Fruit Cup",
                    mealSlot: .snack,
                    baseServings: 1,
                    ingredients: [
                        RecipeIngredient(name: "Cottage Cheese", canonicalName: "cottage cheese", quantityBaseUnit: 180, baseUnit: "g"),
                        RecipeIngredient(name: "Pineapple", canonicalName: "pineapple", quantityBaseUnit: 100, baseUnit: "g"),
                        RecipeIngredient(name: "Almonds", canonicalName: "almonds", quantityBaseUnit: 20, baseUnit: "g")
                    ],
                    macrosPerServing: MacroBreakdown(proteinG: 24, carbsG: 19, fatG: 11, calories: 270),
                    instructions: ["Top cottage cheese with pineapple and almonds."],
                    dietTags: ["high-protein", "vegetarian", "gluten-free", "celiac-friendly", "diabetic-friendly"]
                ),
                Recipe(
                    id: "s3",
                    title: "Greek Yogurt Cocoa Bowl",
                    mealSlot: .snack,
                    baseServings: 1,
                    ingredients: [
                        RecipeIngredient(name: "Greek Yogurt", canonicalName: "greek yogurt", quantityBaseUnit: 200, baseUnit: "g"),
                        RecipeIngredient(name: "Cocoa Powder", canonicalName: "cocoa powder", quantityBaseUnit: 8, baseUnit: "g"),
                        RecipeIngredient(name: "Raspberries", canonicalName: "raspberries", quantityBaseUnit: 60, baseUnit: "g"),
                        RecipeIngredient(name: "Chia Seeds", canonicalName: "chia seeds", quantityBaseUnit: 8, baseUnit: "g")
                    ],
                    macrosPerServing: MacroBreakdown(proteinG: 24, carbsG: 16, fatG: 7, calories: 220),
                    instructions: ["Mix yogurt with cocoa powder.", "Top with raspberries and chia seeds."],
                    dietTags: ["high-protein", "vegetarian", "gluten-free", "celiac-friendly", "diabetic-friendly"]
                ),
                Recipe(
                    id: "s4",
                    title: "Egg and Veg Snack Box",
                    mealSlot: .snack,
                    baseServings: 1,
                    ingredients: [
                        RecipeIngredient(name: "Eggs", canonicalName: "eggs", quantityBaseUnit: 2, baseUnit: "count"),
                        RecipeIngredient(name: "Cucumber", canonicalName: "cucumber", quantityBaseUnit: 120, baseUnit: "g"),
                        RecipeIngredient(name: "Hummus", canonicalName: "hummus", quantityBaseUnit: 45, baseUnit: "g")
                    ],
                    macrosPerServing: MacroBreakdown(proteinG: 17, carbsG: 13, fatG: 13, calories: 240),
                    instructions: ["Pack hard-boiled eggs with sliced cucumber and hummus."],
                    dietTags: ["high-protein", "vegetarian", "gluten-free", "celiac-friendly", "diabetic-friendly"]
                ),
                Recipe(
                    id: "s5",
                    title: "Edamame Citrus Cup",
                    mealSlot: .snack,
                    baseServings: 1,
                    ingredients: [
                        RecipeIngredient(name: "Shelled Edamame", canonicalName: "edamame", quantityBaseUnit: 140, baseUnit: "g"),
                        RecipeIngredient(name: "Orange", canonicalName: "orange", quantityBaseUnit: 80, baseUnit: "g"),
                        RecipeIngredient(name: "Sesame Seeds", canonicalName: "sesame seeds", quantityBaseUnit: 8, baseUnit: "g")
                    ],
                    macrosPerServing: MacroBreakdown(proteinG: 20, carbsG: 18, fatG: 9, calories: 240),
                    instructions: ["Toss edamame with orange pieces and sesame seeds."],
                    dietTags: ["vegan", "gluten-free", "celiac-friendly", "diabetic-friendly"]
                ),
                Recipe(
                    id: "s6",
                    title: "Protein Chia Pudding",
                    mealSlot: .snack,
                    baseServings: 1,
                    ingredients: [
                        RecipeIngredient(name: "Milk", canonicalName: "milk", quantityBaseUnit: 200, baseUnit: "ml"),
                        RecipeIngredient(name: "Chia Seeds", canonicalName: "chia seeds", quantityBaseUnit: 24, baseUnit: "g"),
                        RecipeIngredient(name: "Protein Powder", canonicalName: "protein powder", quantityBaseUnit: 25, baseUnit: "g"),
                        RecipeIngredient(name: "Strawberries", canonicalName: "strawberries", quantityBaseUnit: 70, baseUnit: "g")
                    ],
                    macrosPerServing: MacroBreakdown(proteinG: 30, carbsG: 17, fatG: 11, calories: 290),
                    instructions: ["Whisk milk and protein powder.", "Stir in chia seeds and chill until set, then top with berries."],
                    dietTags: ["high-protein", "gluten-free", "celiac-friendly", "diabetic-friendly"]
                )
            ]
        }
    }
}
