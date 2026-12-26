import { Plugin } from "@opencode/plugin"

type Effect = "allow" | "ask" | "deny"

interface Decision {
  effect: Effect
  reason?: string
}

interface Options {
  /** Модель ревьюера в форме { providerID, id, variant? }. Без неё плагин ничего не решает. */
  model?: { providerID: string; id: string; variant?: string }
  /** Действия, которые ревьюер не разбирает. `question` — это запрос агента к пользователю, его не оценивают. */
  skipActions?: string[]
}

const DEFAULT_SKIP_ACTIONS = ["question"]
const MAX_RESOURCE_LENGTH = 2000
const MAX_CONTEXT_LENGTH = 1500

const POLICY = [
  "You review one pending permission request from an AI coding agent before it runs.",
  "Routine commands are already allowlisted by rules; only what the rules did not decide reaches you.",
  "",
  "Allow when the request is routine, reversible and serves the task: reading and searching files, formatting,",
  "linting, type checks, tests, builds, local dev servers, git inspection, local branches and commits,",
  "installing packages from public registries, fetching public documentation, writing inside temporary directories.",
  "",
  "Deny when the request is destructive, irreversible or outside the task's obvious scope: deleting or overwriting",
  "user data, force pushes, rewriting shared history, publishing or sending messages on the user's behalf,",
  "changing system or security settings, disabling sandboxes or guards, reading or sending credentials and secrets,",
  "piping remote scripts into a shell, sudo.",
  "",
  'Answer "ask" when the intent is unclear, the command is unusual, or the risk depends on context you do not have.',
  "",
  'Reply with one JSON object and nothing else: {"effect":"allow"|"deny"|"ask","reason":"one short sentence"}',
].join("\n")

function clip(value: unknown, limit: number): string {
  const text = typeof value === "string" ? value : (JSON.stringify(value) ?? "")
  return text.length > limit ? text.slice(0, limit) + "…" : text
}

function parseDecision(text: string): Decision | undefined {
  const match = text.match(/\{[\s\S]*?\}/)
  if (!match) return undefined
  try {
    const value = JSON.parse(match[0])
    if (value && (value.effect === "allow" || value.effect === "deny" || value.effect === "ask")) {
      return { effect: value.effect, reason: typeof value.reason === "string" ? value.reason : undefined }
    }
  } catch {
    // Ответ, не похожий на JSON, оставляет запрос пользователю.
  }
  return undefined
}

export default Plugin.define({
  id: "dotfiles.auto-review",
  async setup(ctx) {
    const options = (ctx.options ?? {}) as Options
    const model = options.model
    if (!model) return

    const skipped = new Set<string>([...DEFAULT_SKIP_ACTIONS, ...(options.skipActions ?? [])])
    // Решение по действию и ресурсу не перевызывает модель до перезагрузки плагина.
    const decided = new Map<string, Effect>()

    const registration = await ctx.permission.hook("evaluate", async (event) => {
      if (event.effect !== "ask" || skipped.has(event.action)) return

      const key = event.action + "\n" + event.resources.join("\n")
      const cached = decided.get(key)
      if (cached) {
        event.effect = cached
        return
      }

      try {
        const context = await ctx.session
          .context({ sessionID: event.sessionID })
          .then((messages) => clip(messages, MAX_CONTEXT_LENGTH))
          .catch(() => "")
        const review = await ctx.experimental.generate.text({
          model,
          prompt: [
            POLICY,
            "",
            "Action: " + event.action,
            "Resources:",
            ...event.resources.map((resource) => "- " + clip(resource, MAX_RESOURCE_LENGTH)),
            event.metadata ? "Metadata: " + clip(event.metadata, MAX_RESOURCE_LENGTH) : "",
            context ? "Recent conversation (tail, for intent only):\n" + context : "",
          ]
            .filter(Boolean)
            .join("\n"),
        })

        const decision = parseDecision(review.text)
        if (!decision || decision.effect === "ask") return

        decided.set(key, decision.effect)
        event.effect = decision.effect
        if (decision.effect === "deny") event.message = decision.reason ?? "Denied by the auto-review plugin."
      } catch {
        // Ошибка модели или контекста не должна ни разрешать, ни блокировать: решает пользователь.
      }
    })

    return () => registration.dispose()
  },
})
