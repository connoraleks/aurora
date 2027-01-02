package live.bookworms.reader.css

import live.bookworms.reader.book.XmlNode
import live.bookworms.reader.book.isSpace
import live.bookworms.reader.book.trimmed
import live.bookworms.reader.book.words

/**
 * Names, classes, ids, attributes, `:first-child` and its like, `:not()`, and who is inside or beside
 * whom. A selector with anything else isn't read at all: a rule left out does less harm than one
 * in the wrong place.
 */
class Selector private constructor(private val parts: List<Part>, private val joints: List<Char>, val pseudoElement: String?) {
    val specificity: Int = parts.sumOf { it.specificity } + if (pseudoElement == null) 0 else 1

    fun matches(node: XmlNode): Boolean = matches(parts.lastIndex, node, Steps())

    /** Many alike in a row can stand beside each other in more ways than anybody can try. */
    private class Steps { var left = 10_000 }

    private fun matches(at: Int, node: XmlNode, steps: Steps): Boolean {
        if (steps.left-- <= 0) return false
        if (!parts[at].matches(node)) return false
        if (at == 0) return true
        return when (joints[at - 1]) {
            '>' -> node.parent?.let { matches(at - 1, it, steps) } ?: false
            '+' -> node.previousElementSibling?.let { matches(at - 1, it, steps) } ?: false
            '~' -> generateSequence(node.previousElementSibling) { it.previousElementSibling }.any { matches(at - 1, it, steps) }
            else -> generateSequence(node.parent) { it.parent }.any { matches(at - 1, it, steps) }
        }
    }

    private class AttributeTest(val name: String, val how: Char, val value: String) {
        fun matches(node: XmlNode): Boolean {
            val actual = node.attribute(name) ?: return false
            return when (how) {
                '=' -> actual == value
                '~' -> value in actual.words()
                '|' -> actual == value || actual.startsWith("$value-")
                '^' -> value.isNotEmpty() && actual.startsWith(value)
                '$' -> value.isNotEmpty() && actual.endsWith(value)
                '*' -> value.isNotEmpty() && value in actual
                else -> true
            }
        }
    }

    private class Part {
        var element: String? = null
        val ids = ArrayList<String>()
        val classes = ArrayList<String>()
        val attributes = ArrayList<AttributeTest>()
        val pseudos = ArrayList<String>()
        val nots = ArrayList<Part>()

        val specificity: Int get() {
            val all = nots + this
            return all.sumOf { it.ids.size } * 10000 + all.sumOf { it.classes.size + it.attributes.size + it.pseudos.size } * 100 + all.count { it.element != null }
        }

        fun matches(node: XmlNode): Boolean = node.isElement && (element == null || element == node.name) &&
            ids.all { it == node.id } && (classes.isEmpty() || node.classes.containsAll(classes)) &&
            attributes.all { it.matches(node) } && pseudos.all { stands(it, node) } && nots.none { it.matches(node) }

        private fun stands(pseudo: String, node: XmlNode) = when (pseudo) {
            "first-child" -> node.previousElementSibling == null
            "last-child" -> node.isLastElementChild
            "only-child" -> node.previousElementSibling == null && node.isLastElementChild
            "first-of-type" -> node.parent?.let { p -> p.elementChildren.first { it.name == node.name } === node } ?: true
            "last-of-type" -> node.parent?.let { p -> p.elementChildren.last { it.name == node.name } === node } ?: true
            else -> node.parent == null // root
        }
    }

    companion object {
        fun parse(text: String): Selector? = Scanner(text.trimmed()).selector()

        private val elements = setOf("first-letter", "first-line", "before", "after")
        private val places = setOf("first-child", "last-child", "only-child", "first-of-type", "last-of-type", "root")
    }

    private class Scanner(private val s: String) {
        private var at = 0
        private val more get() = at < s.length
        private fun next(c: Char) = (more && s[at] == c).also { if (it) at++ }
        private fun spaces(): Boolean {
            val from = at
            while (more && s[at].isSpace()) at++
            return at > from
        }

        fun selector(): Selector? {
            val parts = ArrayList<Part>()
            val joints = ArrayList<Char>()
            var joint: Char? = null
            var pseudoElement: String? = null
            while (more) {
                val apart = spaces()
                if (!more) break
                if (s[at] in ">+~") { joint = s[at++]; continue }
                if (parts.isNotEmpty()) joints += joint ?: if (apart) ' ' else return null
                else if (joint != null) return null
                joint = null
                if (pseudoElement != null) return null
                val (part, pseudo) = part() ?: return null
                parts += part
                pseudoElement = pseudo
            }
            return if (parts.isEmpty() || joint != null) null else Selector(parts, joints, pseudoElement)
        }

        private fun isNamePart(c: Char) = c.isLetterOrDigit() || c == '-' || c == '_' || c == '\\' || c.code > 0x7F

        private fun name(): String? {
            val found = StringBuilder()
            while (more) {
                if (next('\\')) {
                    // By number is rare in books: the character behind it is meant as it is.
                    if (more) found.append(s[at++])
                    continue
                }
                if (!isNamePart(s[at])) break
                found.append(s[at++])
            }
            return found.toString().ifEmpty { null }
        }

        /** `ns|name` becomes `ns:name`, and `*|name` only `name`. */
        private fun qualifiedName(): String? {
            val first = if (next('*')) "*" else name() ?: return null
            if (!more || s[at] != '|' || at + 1 >= s.length || s[at + 1] == '=') return first
            at++
            val local = name() ?: return null
            return if (first == "*") local else "$first:$local"
        }

        private fun part(depth: Int = 0): Pair<Part, String?>? {
            if (depth > 32) return null
            val part = Part()
            var any = false
            while (more) {
                val c = s[at]
                when {
                    c == '*' -> {
                        at++
                        if (next('|')) part.element = (name() ?: return null).lowercase()
                    }
                    isNamePart(c) && !c.isDigit() && !any -> part.element = (qualifiedName() ?: return null).substringAfterLast(':').lowercase()
                    c == '.' -> { at++; part.classes += name() ?: return null }
                    c == '#' -> { at++; part.ids += name() ?: return null }
                    c == '[' -> { at++; part.attributes += attribute() ?: return null }
                    c == ':' -> {
                        at++
                        val double = next(':')
                        val name = (name() ?: return null).lowercase()
                        when {
                            name in elements -> return part to name
                            double -> return null
                            name in places -> part.pseudos += name
                            name == "not" -> {
                                if (!next('(')) return null
                                spaces()
                                val (inner, pseudo) = part(depth + 1) ?: return null
                                spaces()
                                if (pseudo != null || !next(')')) return null
                                part.nots += inner
                            }
                            else -> return null
                        }
                    }
                    else -> break
                }
                any = true
            }
            return if (any) part to null else null
        }

        private fun attribute(): AttributeTest? {
            spaces()
            val name = (qualifiedName() ?: return null).lowercase()
            spaces()
            if (!more) return null
            if (next(']')) return AttributeTest(name, ' ', "")
            val how = s[at]
            if (how !in "=~|^$*") return null
            at += if (how == '=') 1 else 2
            spaces()
            if (!more) return null
            val value = if (s[at] == '"' || s[at] == '\'') {
                val end = s.indexOf(s[at], at + 1)
                if (end < 0) return null
                s.substring(at + 1, end).also { at = end + 1 }
            } else name() ?: return null
            spaces()
            // "i" and "s" say whether capitals matter. They are read past.
            if (next('i') || next('s')) spaces()
            return if (next(']')) AttributeTest(name, how, value) else null
        }
    }
}
