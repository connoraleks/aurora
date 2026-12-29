package live.bookworms.rules

/**
 * "How did you hear about Book Worms?": the website's choices (src/domain/signup-answers.ts), in
 * its order. [key] is what is saved.
 */
enum class HeardFrom(val key: String, val label: String) {
    Friend("friend", "A friend"),
    Club("club", "My book club"),
    AppStore("app_store", "App Store"),
    Social("social", "Social media"),
    Reddit("reddit", "Reddit"),
    Search("search", "Web search"),
    Other("other", "Somewhere else"),
}
