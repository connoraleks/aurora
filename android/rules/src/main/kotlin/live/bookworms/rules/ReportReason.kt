package live.bookworms.rules

/** Why you report something (ReportReason on the iPhone, report_reason in the database). */
enum class ReportReason(val label: String) {
    Spoilers("Unmarked spoilers"),
    Harassment("Harassment or bullying"),
    Hate("Hate speech"),
    Sexual("Sexual content"),
    Spam("Spam"),
    Piracy("Sharing book files or piracy"),
    Other("Something else"),
    ;

    val key: String get() = name.lowercase()
}
