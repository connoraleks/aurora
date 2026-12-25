import { blockAction } from "@/app/(app)/friends/actions";
import { AskFirst } from "@/components/ui/ask-first";

/**
 * "Block Maya?", asked wherever someone can be blocked (their profile's menu, a chat's), in the
 * words the iPhone app uses. Blocking ends a friendship, which unblocking doesn't bring back.
 */
export function BlockPerson({ person, onCancel }: { person: { id: string; display_name: string }; onCancel: () => void }) {
  return (
    <AskFirst
      question={`Block ${person.display_name}?`}
      detail="You won't see each other anywhere in Book Worms, and any friendship ends. They aren't told."
      confirmLabel="Block"
      danger
      action={blockAction}
      fields={{ userId: person.id }}
      onCancel={onCancel}
    />
  );
}
