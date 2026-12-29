package live.bookworms.rules

/**
 * What a person typed, with any keyboard's digits (٤٢, ४२) turned into 0 to 9 and the spaces
 * around it gone. Rules read numbers from this, never with the phone's language: a German or
 * Arabic phone has to save the same place.
 */
internal fun String.typed(): String =
    map { if (it.isDigit()) Character.digit(it, 10).digitToChar() else it }.joinToString("").trim()

/** A whole number and nothing else, or null: also when it's too long to be one. */
internal fun String.typedWhole(): Int? = typed().takeIf { text -> text.isNotEmpty() && text.all { it in '0'..'9' } }?.toIntOrNull()
