package live.bookworms.app.clubs

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.io.Serializable
import java.time.ZoneId
import live.bookworms.app.R
import live.bookworms.app.design.Avatar
import live.bookworms.app.design.Choice
import live.bookworms.app.design.ChoiceMenu
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.MenuButton
import live.bookworms.app.design.OnCard
import live.bookworms.app.design.Overline
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.TextButton
import live.bookworms.app.design.TextIcon
import live.bookworms.app.design.Theme
import live.bookworms.app.design.reaching
import live.bookworms.app.design.seen
import live.bookworms.app.friends.EmojiPill
import live.bookworms.app.friends.Pills
import live.bookworms.app.friends.SaidBy
import live.bookworms.app.friends.SaidLine
import live.bookworms.rules.Comment
import live.bookworms.rules.Days
import live.bookworms.rules.Discussion
import live.bookworms.rules.LastHere
import live.bookworms.rules.Passage
import live.bookworms.rules.Passages
import live.bookworms.rules.TalkItem
import live.bookworms.rules.Tally
import live.bookworms.rules.WordFilter
import live.bookworms.rules.Words

/** What somebody began to write: an answer to a comment ([to]) that opens no earlier than the [floor], something on a [passage], or else something new, [about] what was picked on the page. */
data class Begun(val to: String? = null, val floor: Double = 0.0, val passage: String? = null, val about: String? = null) : Serializable

/** Who reads the discussion, and how: [runs] the club, [covers] words some would rather not read, what's new to them, and how many [pages] their book has. */
internal class TalkReader(val me: String, val runs: Boolean, val covers: Boolean, val news: LastHere, val pages: Int?) {
    fun words(comment: Comment) = if (comment.authorId == me) comment.body else WordFilter.shown(comment.body, covers)
}

/** What can be done with what was said. [busy] while a change of a comment is on its way. */
internal class TalkMoves(
    val person: (username: String) -> Unit, val write: (Begun) -> Unit, val edit: (Comment) -> Unit, val delete: (Comment) -> Unit, val hide: (Comment, on: Boolean) -> Unit, val report: (Comment) -> Unit, val copy: (String) -> Unit,
    val react: (Comment, kind: String, on: Boolean) -> Unit, val reactTo: (Passage, kind: String, on: Boolean) -> Unit, val busy: Boolean,
)

internal val Comment.who get() = author?.name ?: "Former member"

/** A passage with what was said about it, or a thread by itself. */
@Composable
internal fun TalkCard(item: TalkItem, reader: TalkReader, moves: TalkMoves) = GlassPanel(Modifier.fillMaxWidth(), padding = 18.dp) {
    Column(verticalArrangement = Arrangement.spacedBy(18.dp)) {
        val passage = item.passage
        if (passage != null) {
            PassageHeading(passage, reader)
            val said = item.threads.flatMap { listOf(it.comment) + it.replies }.filter { !it.deleted }.sortedBy { Days.instant(it.at) }
            for (comment in said) CommentRow(comment, reader, moves, Begun(comment.id, comment.anchor, passage.id), onPassage = true)
            Emojis(passage, moves) { SmallPill(if (said.isEmpty()) "Comment" else "Reply", { moves.write(Begun(said.firstOrNull()?.id, passage.anchor, passage.id)) }) }
        } else for (thread in item.threads) {
            val first = thread.comment
            if (first.deleted) Text("Comment deleted.", color = Theme.colors.inkMuted, style = Theme.footnote.copy(fontStyle = FontStyle.Italic))
            else CommentRow(first, reader, moves, Begun(first.id, first.anchor), orphan = thread.orphan)
            if (thread.replies.isNotEmpty()) {
                val line = Theme.colors.line
                Column(Modifier.fillMaxWidth().drawBehind { drawLine(line, Offset(1.dp.toPx(), 0f), Offset(1.dp.toPx(), size.height), 2.dp.toPx()) }.padding(start = if (Theme.largeText) 10.dp else 18.dp), verticalArrangement = Arrangement.spacedBy(18.dp)) {
                    for (reply in thread.replies) CommentRow(reply, reader, moves, Begun(reply.id, maxOf(first.anchor, reply.anchor)))
                }
            }
        }
    }
}

/** What a passage is about: its words, or where it is. */
@Composable
internal fun PassageHeading(passage: Passage, reader: TalkReader) {
    val quote = passage.quote
    if (quote != null) Text("“${WordFilter.shown(quote, reader.covers)}”", Modifier.semantics { heading() }, style = Theme.display(17).copy(fontStyle = FontStyle.Italic, fontWeight = FontWeight.Normal, lineHeight = Theme.body.lineHeight))
    else Text(Passages.place(passage, reader.pages), Modifier.semantics { heading() }, color = Theme.colors.inkMuted, style = Theme.callout.copy(fontWeight = FontWeight.Medium))
}

/** The emoji on a passage, one for any other, and what stands [after] them. */
@Composable
private fun Emojis(passage: Passage, moves: TalkMoves, after: @Composable () -> Unit) = Pills {
    for (tally in passage.reactions) Passages.EMOJI.find { it.kind == tally.kind }?.let { EmojiPill(it.emoji, it.label, tally.count, tally.mine, "React") { moves.reactTo(passage, tally.kind, !tally.mine) } }
    var open by remember { mutableStateOf(false) }
    Box {
        Box(Modifier.reaching().clip(CircleShape).clickable(role = Role.Button) { open = true }.semantics { contentDescription = "Add a reaction" }.size(48.dp), contentAlignment = Alignment.Center) {
            Box(Modifier.seen().border(1.dp, Theme.colors.line, CircleShape).padding(horizontal = 14.dp, vertical = 7.dp)) { TextIcon(R.drawable.plus, 18.dp, Theme.colors.ink) }
        }
        OnCard { DropdownMenu(open, { open = false }, shape = RoundedCornerShape(18.dp), containerColor = Theme.card.surfaceRaised) {
            val mine = passage.reactions.filter { it.mine }.mapTo(HashSet()) { it.kind }
            Column(Modifier.padding(horizontal = 8.dp)) {
                for (line in Passages.EMOJI.chunked(6)) Row {
                    for (emoji in line) {
                        val on = emoji.kind in mine
                        Box(
                            Modifier.size(48.dp).clip(RoundedCornerShape(12.dp)).then(if (on) Modifier.background(Theme.colors.accentSoft) else Modifier).clickable(role = Role.Button) {
                                open = false
                                moves.reactTo(passage, emoji.kind, !on)
                            }.semantics {
                                contentDescription = emoji.label
                                selected = on
                            },
                            contentAlignment = Alignment.Center,
                        ) { Text(emoji.emoji, style = Theme.body.copy(fontSize = with(LocalDensity.current) { 24.dp.toSp() })) }
                    }
                }
            }
        } }
    }
    after()
}

/** A comment: who said it, where in the book and when, and the words back. [reply] is how an answer to it begins. [onPassage] the words back are given from its menu, as the emoji stand under it. */
@Composable
private fun CommentRow(comment: Comment, reader: TalkReader, moves: TalkMoves, reply: Begun, orphan: Boolean = false, onPassage: Boolean = false) {
    val mine = comment.authorId == reader.me
    val whose = if (mine) "your comment" else "${Words.possessive(comment.who)} comment"
    val tally = Discussion.tally(comment.reactions, reader.me)
    val words = reader.words(comment)
    var asked by remember { mutableStateOf(false) }
    val choices = buildList {
        add(Choice("Reply", R.drawable.reply) { moves.write(reply) })
        if (onPassage) add(Choice("React", R.drawable.heart, more = { tally.map { Choice(Discussion.REACTIONS.getValue(it.kind), on = it.mine) { moves.react(comment, it.kind, !it.mine) } } }))
        add(Choice("Copy", R.drawable.copy) { moves.copy(words) })
        if (mine) {
            add(Choice("Edit", R.drawable.edit, enabled = !moves.busy) { moves.edit(comment) })
            add(Choice("Delete", R.drawable.remove, danger = true, apart = true, enabled = !moves.busy) { moves.delete(comment) })
        } else {
            val hidden = comment.hiddenAt != null
            if (reader.runs) add(Choice(if (hidden) "Unhide" else "Hide", if (hidden) R.drawable.visibility else R.drawable.visibility_off, enabled = !moves.busy) { moves.hide(comment, !hidden) })
            add(Choice("Report", R.drawable.flag, apart = true) { moves.report(comment) })
        }
    }
    SaidLine(
        comment.who, comment.author?.let { { moves.person(it.username) } }, hold = { asked = true },
        does = { MenuButton("More for $whose", asked, { asked = it }, choices = choices) }, picture = { Avatar(comment.author?.avatarUrl, comment.who, Modifier.size(32.dp)) },
        under = { Back(comment, tally, whose, if (mine) "Reply to your comment" else "Reply to ${comment.who}", moves, reply, onPassage) },
    ) {
        val place = Discussion.chip(comment.anchor, comment.label)
        val edited = if (comment.editedAt != null) " · edited" else ""
        val small = Theme.footnote
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(4.dp), itemVerticalAlignment = Alignment.CenterVertically) {
            SaidBy(comment.who)
            if (onPassage) Text("$place$edited", color = Theme.colors.inkMuted, maxLines = if (Theme.largeText) Int.MAX_VALUE else 1, overflow = TextOverflow.Ellipsis, style = small)
            else ClubTag(place, strong = comment.anchor > 0, lines = if (Theme.largeText) Int.MAX_VALUE else 1)
            if (Discussion.isNew(comment, reader.news, reader.me)) Overline("New", Theme.colors.accent)
        }
        if (!onPassage) Text("${Days.dayTime(Days.instant(comment.at), ZoneId.systemDefault())}$edited", color = Theme.colors.inkMuted, style = small)
        if (comment.hiddenAt != null) ClubTag("Hidden by an admin", strong = false, lines = Int.MAX_VALUE)
        if (orphan) Text("Reply to a comment you can't see", color = Theme.colors.inkMuted, style = small)
        Text(words, Modifier.padding(top = 2.dp), color = Theme.colors.ink, style = Theme.callout)
    }
}

/** The words readers gave back, yours filled in, and what you can say to it. */
@Composable
private fun Back(comment: Comment, tally: List<Tally>, whose: String, answer: String, moves: TalkMoves, reply: Begun, onPassage: Boolean) {
    val (given, rest) = tally.partition { it.count > 0 }
    if (onPassage && given.isEmpty()) return
    Box(Modifier.padding(top = 12.dp)) { Pills {
        for (one in given) {
            val label = Discussion.REACTIONS.getValue(one.kind)
            val count = Words.formatCount(one.count)
            SmallPill("$label $count", { moves.react(comment, one.kind, !one.mine) }, says = "$label, $count", on = one.mine, strong = one.mine)
        }
        if (onPassage) return@Pills
        val style = Theme.footnote.copy(fontWeight = FontWeight.SemiBold)
        if (rest.isNotEmpty()) Box {
            var open by remember { mutableStateOf(false) }
            TextButton("React", { open = true }, Modifier.reaching().semantics { contentDescription = "React to $whose" }, style = style)
            ChoiceMenu(open, { open = false }, rest.map { Choice(Discussion.REACTIONS.getValue(it.kind)) { moves.react(comment, it.kind, true) } })
        }
        TextButton("Reply", { moves.write(reply) }, Modifier.padding(start = if (Theme.largeText) 12.dp else 0.dp).reaching().semantics { contentDescription = answer }, style = style)
    } }
}
