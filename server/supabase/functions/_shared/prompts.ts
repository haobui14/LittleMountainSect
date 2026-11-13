import type { Anthropic, z } from "./deps.ts";
import {
  ELDER,
  type Locale,
  PILL_NAMES,
  QUIRKS,
  REALM_NAMES,
  SIDE_EFFECT_TEXT,
  type SideEffect,
  SPIRIT_ROOT_NAMES,
  SPIRIT_ROOTS,
  TECHNIQUE_NAMES,
  TECHNIQUES,
} from "./cast.ts";
import { type CacheTtl, MAX_TOKENS, type RequestKind } from "./config.ts";
import { fill, PLACES, PROBLEMS } from "./events.ts";
import { TRAVEL_PLACES } from "./travel.ts";
import {
  BUILDING_NAMES,
  factSentences,
  rankName,
  relationshipWords,
  RESOURCE_NAMES,
  resourceList,
  rivalTitle,
} from "./facts.ts";
import {
  BUILDINGS,
  type ChatReply,
  ChatReplySchema,
  type ChatRequest,
  type DiscipleCard,
  type ElderSect,
  type EveningReply,
  EveningReplySchema,
  type EveningRequest,
  type EventReply,
  EventReplySchema,
  type EventRequest,
  type LetterReply,
  LetterReplySchema,
  type LetterRequest,
} from "./schemas.ts";
import {
  LANGUAGE_RULES,
  TASK_CHAT,
  TASK_EVENING,
  TASK_EVENT,
  TASK_LETTER,
  WORLD_RULES,
} from "./world.ts";

/** Everything needed for one Messages API call, minus the model settings. */
export interface BuiltPrompt<T> {
  kind: RequestKind;
  system: Anthropic.TextBlockParam[];
  messages: Anthropic.MessageParam[];
  maxTokens: number;
  schema: z.ZodType<T>;
}

export interface PromptOptions {
  /** TTL for the shared world and task blocks. Character blocks always use 5 minutes. */
  cacheTtl: CacheTtl;
}

const PRONOUNS: Record<DiscipleCard["pronouns"], string> = {
  he: "he/him",
  she: "she/her",
  they: "they/them",
};

/**
 * Player-written text goes inside tags, so it must not be able to close them.
 * Angle brackets become look-alike guillemets; the meaning survives.
 */
export function defuse(text: string): string {
  return text.replaceAll("<", "‹").replaceAll(">", "›");
}

/**
 * The cached start of every prompt: the world rules, the language block for
 * the request's language, then the task. Each is a cache breakpoint, so all
 * requests share the world rules and requests in one language share more.
 */
function sharedBlocks(
  task: string,
  locale: Locale,
  options: PromptOptions,
): Anthropic.TextBlockParam[] {
  const cache = { type: "ephemeral" as const, ttl: options.cacheTtl };
  return [
    { type: "text", text: WORLD_RULES, cache_control: cache },
    { type: "text", text: LANGUAGE_RULES[locale], cache_control: cache },
    { type: "text", text: task, cache_control: cache },
  ];
}

function characterBlock(text: string): Anthropic.TextBlockParam {
  return { type: "text", text, cache_control: { type: "ephemeral", ttl: "5m" } };
}

/** Why a disciple can't choose what to do tomorrow. */
const AWAY: Record<string, string> = {
  home: "Can't choose tomorrow",
  mission: "Away on a mission tomorrow",
  lost: "Lost on the mountain",
  left: "Has left the sect for now",
  travel: "Away travelling",
  ascended: "Ascended to the heavens today",
  elder: "An Elder of the sect, who teaches instead of taking tasks",
};

/** First line of every user message: the reply language, stated plainly. */
function localeLine(locale: Locale): string {
  return `Locale: ${locale} (write only in ${locale === "vi" ? "Vietnamese" : "English"})`;
}

export function describeDisciple(card: DiscipleCard, locale: Locale): string {
  const quirks = card.quirks.map((id) => QUIRKS[id][locale]).join("; ");
  const lines = [
    `Name: ${card.name} (${PRONOUNS[card.pronouns]}), ${
      card.role === "elder" ? "an Elder of the sect (once a disciple)" : "a disciple of the sect"
    }. Id: ${card.id}.`,
    `Spirit root: ${SPIRIT_ROOT_NAMES[card.spirit_root][locale]}. ` +
    `Realm: ${REALM_NAMES[card.realm][locale]}.`,
    `Quirks: ${quirks}.`,
    `Mood: ${card.mood} (from -10, miserable, to 10, delighted). ` +
    `Loyalty to the Sect Master: ${card.loyalty} of 100.`,
  ];
  if (card.technique) {
    const technique = TECHNIQUES[SPIRIT_ROOTS.indexOf(card.spirit_root)];
    lines.push(`Technique: ${TECHNIQUE_NAMES[technique]}, level ${card.technique} of 3.`);
  }
  const now = (card.effects ?? []).map((e) =>
    e === "injured" ? "is injured" : SIDE_EFFECT_TEXT[e as SideEffect]
  );
  if (card.status === "lost") now.push("is lost on the mountain");
  if (card.status === "left") now.push("has left the sect for a while");
  if (card.status === "mission") now.push("is away on a mission");
  if (card.status === "travel") now.push("is away travelling the world");
  if (card.status === "ascended") now.push("ascended to the heavens today");
  if (now.length > 0) lines.push(`Right now: ${card.name} ${now.join("; ")}.`);
  return lines.join("\n");
}

function memoriesSection(name: string, memories: string[]): string {
  if (memories.length === 0) return `${name} has no memories of the Sect Master yet.`;
  return `What ${name} remembers, oldest first:\n` +
    memories.map((m) => `- ${defuse(m)}`).join("\n");
}

/**
 * The sect as it stands today, for the Elder's tips. It goes in the user
 * message, not the cached character block, since it changes every day.
 */
export function describeSect(sect: ElderSect): string {
  const built: string[] = [];
  const unbuilt: string[] = [];
  for (const id of BUILDINGS) {
    const level = sect.buildings[id];
    if (level === undefined) continue;
    const name = BUILDING_NAMES[id] ?? id;
    const cost = sect.costs[id] ?? 0;
    const next = cost > 0 ? `, next level ${cost} Spirit Stones` : ", at its top level";
    if ((level ?? 0) > 0) built.push(`${name} (level ${level}${next})`);
    else unbuilt.push(cost > 0 ? `${name} (${cost} Spirit Stones)` : name);
  }
  const lines = [
    `Day ${sect.day}. Rank: ${rankName(sect.rank)}. ` +
    `Resources: ${resourceList(sect.resources) || "nothing at all"}.`,
    `Built: ${built.join("; ") || "nothing yet"}.`,
    `Not built yet: ${unbuilt.join("; ") || "none"}.`,
  ];
  if (sect.hopeful_cost > 0) {
    lines.push(
      `A hopeful waits at the gate until day ${sect.hopeful_until}; ` +
        `taking them in costs ${sect.hopeful_cost} Spirit Stones.`,
    );
  }
  for (const trade of sect.trades) {
    lines.push(
      `Trade open today: ${rivalTitle(trade.rival)} gives ${resourceList(trade.get)} ` +
        `for ${resourceList(trade.give)}.`,
    );
  }
  lines.push(
    `Disciples ready to break through: ${sect.ready}. Away on missions: ${sect.away}.`,
  );
  return `<sect_today>\n${lines.join("\n")}\n</sect_today>`;
}

function conversation(
  request: ChatRequest,
  speaker: string,
): Anthropic.MessageParam[] {
  const lines = request.recent.map((turn) =>
    `${turn.from === "player" ? "Sect Master" : speaker}: ${defuse(turn.text)}`
  );
  const history = lines.length > 0
    ? `<recent_conversation>\n${lines.join("\n")}\n</recent_conversation>\n`
    : "";
  const sect = request.kind === "elder" && request.sect ? `${describeSect(request.sect)}\n` : "";
  return [{
    role: "user",
    content: `${localeLine(request.locale)}\n${sect}${history}` +
      `<player_message>${defuse(request.message)}</player_message>`,
  }];
}

/** A chat line from a disciple or the Elder. `memories` are oldest first. */
export function buildChat(
  request: ChatRequest,
  memories: string[],
  options: PromptOptions,
): BuiltPrompt<ChatReply> {
  let character: string;
  let speaker: string;
  if (request.kind === "chat") {
    speaker = request.disciple.name;
    character = `# The character\n${describeDisciple(request.disciple, request.locale)}\n\n` +
      memoriesSection(speaker, memories);
  } else {
    speaker = ELDER.name[request.locale];
    character = `# The character\nName: ${speaker}\n${ELDER.card}\n\n${ELDER.knowledge}`;
  }
  return {
    kind: request.kind,
    system: [...sharedBlocks(TASK_CHAT, request.locale, options), characterBlock(character)],
    messages: conversation(request, speaker),
    maxTokens: MAX_TOKENS[request.kind],
    schema: ChatReplySchema,
  };
}

/**
 * A surprise event. The game sends only ids; the catalog (events.ts) says
 * what the problem, the place and each choice mean.
 */
export function buildEvent(request: EventRequest, options: PromptOptions): BuiltPrompt<EventReply> {
  const problem = PROBLEMS[request.problem];
  const names = request.disciples.map((d) => d.name);
  const place = PLACES[request.place];
  const disciples = request.disciples.map((d) => describeDisciple(d, request.locale))
    .join("\n\n");
  const choices = Object.entries(problem.choices)
    .map(([id, hint]) => `- id: ${id}; what it does: ${fill(hint, names, place)}`)
    .join("\n");
  return {
    kind: "event",
    system: sharedBlocks(TASK_EVENT, request.locale, options),
    messages: [{
      role: "user",
      content: `${localeLine(request.locale)}\nDay ${request.game_day}.\n# The event\n` +
        `Place: ${place}\nProblem: ${fill(problem.setup, names, place)}\n\n` +
        `# The disciples involved\n${disciples}\n\n# The choices\n${choices}`,
    }],
    maxTokens: MAX_TOKENS.event,
    schema: EventReplySchema,
  };
}

/**
 * A letter home from a travelling disciple. The game sends the place's id and
 * the gift; the catalog (travel.ts) says what the place is like.
 */
export function buildLetter(
  request: LetterRequest,
  options: PromptOptions,
): BuiltPrompt<LetterReply> {
  // Names only: the game shows the amounts, so Claude never repeats a number.
  const gift = [
    ...Object.entries(request.gift).filter(([, n]) => (n ?? 0) > 0).map(([r]) => RESOURCE_NAMES[r]),
    request.item !== "none" ? PILL_NAMES[request.item] : "",
  ].filter((t) => t).join(" and ");
  return {
    kind: "letter",
    system: sharedBlocks(TASK_LETTER, request.locale, options),
    messages: [{
      role: "user",
      content: `${localeLine(request.locale)}\nDay ${request.game_day}.\n# The letter\n` +
        `Where they are: ${TRAVEL_PLACES[request.place]}\n` +
        `Days away from the sect: ${request.days_away}\n` +
        `Enclosed gift: ${gift || "nothing this time, just news"}\n\n` +
        `# The disciple\n${describeDisciple(request.disciple, request.locale)}`,
    }],
    maxTokens: MAX_TOKENS.letter,
    schema: LetterReplySchema,
  };
}

/**
 * A different way into each evening's story, by day, so the stories don't
 * all open the same way or lean on the same jokes.
 */
export const STORY_ANGLES = [
  "open with the weather on the mountain",
  "tell part of it from the kitchen, around the cooking pot",
  "center it on one small moment between two disciples",
  "tell it the way a village gossip would retell it",
  "end with something Patience, the Elder's turtle, does",
  "open with a sound heard around the sect",
  "build it around the day's meals",
  "tell it as the Elder might note it in the sect's records",
  "follow one ordinary object through the day",
] as const;

export function storyAngle(gameDay: number): string {
  return STORY_ANGLES[gameDay % STORY_ANGLES.length];
}

/**
 * The evening story. [memories] maps a disciple id to their newest memories,
 * oldest first; the facts are written up by the server (facts.ts).
 */
export function buildEvening(
  request: EveningRequest,
  memories: Record<string, string[]>,
  options: PromptOptions,
): BuiltPrompt<EveningReply> {
  const disciples = request.disciples.map(({ card, allowed_actions }) => {
    const remembered = memories[card.id] ?? [];
    return [
      describeDisciple(card, request.locale),
      remembered.length > 0
        ? `Remembers: ${remembered.map(defuse).join(" / ")}`
        : "Remembers nothing special yet.",
      allowed_actions.length > 0
        ? `Allowed actions tomorrow: ${allowed_actions.join(", ")}`
        : `${
          AWAY[
            card.role === "elder" && (card.status ?? "home") === "home"
              ? "elder"
              : card.status ?? "mission"
          ]
        }: no allowed actions.`,
    ].join("\n");
  }).join("\n\n");
  const names = new Map(request.disciples.map((d) => [d.card.id, d.card.name]));
  const bonds = request.relationships.map((r) =>
    `- ${names.get(r.a)} and ${names.get(r.b)} are ${relationshipWords(r.score)} (${r.score}).`
  );
  const facts = factSentences(request).map((f) => `- ${f}`);
  return {
    kind: "evening",
    system: sharedBlocks(TASK_EVENING, request.locale, options),
    messages: [{
      role: "user",
      content: `${localeLine(request.locale)}\nDay ${request.game_day}. ` +
        `Sect rank: ${rankName(request.sect.rank)}. ` +
        `Resources: ${resourceList(request.sect.resources) || "nothing at all"}.\n\n` +
        `# The disciples\n${disciples}\n\n` +
        (bonds.length > 0 ? `# Between the disciples\n${bonds.join("\n")}\n\n` : "") +
        `# What happened today\n${facts.length > 0 ? facts.join("\n") : "- A quiet day."}\n\n` +
        `Today's angle: ${storyAngle(request.game_day)}.`,
    }],
    maxTokens: MAX_TOKENS.evening,
    schema: EveningReplySchema,
  };
}
