"use client";

import { useCallback, useEffect, useRef, useState, useSyncExternalStore } from "react";
import { Room, RoomEvent, Track, type RemoteTrack } from "livekit-client";

/**
 * TheONE CALL in the browser. The same accounts, chats, calls and live
 * translation as the iPhone app, for any phone with a current browser.
 * Signs in with the mobile number and a one-time SMS code.
 */

type Lang = "de" | "en";

const TEXT = {
  de: {
    free: "Kostenlos. Anrufe und Nachrichten mit allen auf TheONE CALL.",
    phoneTitle: "Deine Handynummer",
    phoneSub: "Wir schicken dir einmalig einen Code per SMS. Danach bleibst du angemeldet.",
    codeTitle: "Code eingeben",
    codeSub: "Den Code aus der SMS.",
    nameTitle: "Wie heißt du?",
    nameSub: "So sehen dich andere in TheONE CALL.",
    phone: "Handynummer",
    code: "Code aus der SMS",
    name: "Dein Name",
    next: "Weiter",
    chats: "Chats",
    noChats: "Noch keine Chats. Starte einen mit einer Handynummer.",
    newChat: "Neuer Chat",
    newChatSub: "Handynummer der Person, die TheONE CALL hat",
    notFound: "Diese Nummer ist noch nicht auf TheONE CALL.",
    open: "Öffnen",
    message: "Nachricht",
    send: "Senden",
    call: "Anrufen",
    back: "Zurück",
    signOut: "Abmelden",
    translated: "Übersetzt von POWER AI",
    original: "Original",
    showTranslation: "Übersetzung zeigen",
    connecting: "Verbinde…",
    ringing: "Klingelt…",
    ended: "Anruf beendet",
    declined: "Abgelehnt",
    noAnswer: "Keine Antwort",
    busy: "Besetzt",
    failed: "Der Anruf konnte nicht verbunden werden.",
    callingYou: "ruft dich an",
    accept: "Annehmen",
    decline: "Ablehnen",
    mute: "Stumm",
    unmute: "Ton an",
    hangUp: "Auflegen",
    error: "Etwas ist schiefgelaufen. Bitte versuche es noch einmal.",
    codeWrong: "Der Code stimmt nicht.",
    phoneWrong: "Bitte prüfe die Nummer.",
  },
  en: {
    free: "Free. Calls and messages with everyone on TheONE CALL.",
    phoneTitle: "Your mobile number",
    phoneSub: "We send you a code by SMS, once. After that you stay signed in.",
    codeTitle: "Enter the code",
    codeSub: "The code from the SMS.",
    nameTitle: "What is your name?",
    nameSub: "This is how others see you in TheONE CALL.",
    phone: "Mobile number",
    code: "Code from the SMS",
    name: "Your name",
    next: "Continue",
    chats: "Chats",
    noChats: "No chats yet. Start one with a mobile number.",
    newChat: "New chat",
    newChatSub: "Mobile number of someone on TheONE CALL",
    notFound: "This number is not on TheONE CALL yet.",
    open: "Open",
    message: "Message",
    send: "Send",
    call: "Call",
    back: "Back",
    signOut: "Sign out",
    translated: "Translated by POWER AI",
    original: "Original",
    showTranslation: "Show translation",
    connecting: "Connecting…",
    ringing: "Ringing…",
    ended: "Call ended",
    declined: "Declined",
    noAnswer: "No answer",
    busy: "Busy",
    failed: "The call could not be connected.",
    callingYou: "is calling you",
    accept: "Accept",
    decline: "Decline",
    mute: "Mute",
    unmute: "Unmute",
    hangUp: "Hang up",
    error: "Something went wrong. Please try again.",
    codeWrong: "The code is not right.",
    phoneWrong: "Please check the number.",
  },
} as const;

const COUNTRIES: [string, string][] = [
  ["DE", "+49"], ["AT", "+43"], ["CH", "+41"], ["GB", "+44"], ["US", "+1"], ["FR", "+33"], ["IT", "+39"],
  ["ES", "+34"], ["HR", "+385"], ["TR", "+90"], ["AE", "+971"], ["SA", "+966"], ["RU", "+7"], ["CN", "+86"],
  ["JP", "+81"], ["SG", "+65"], ["IN", "+91"],
];

const flag = (code: string) =>
  String.fromCodePoint(...[...code.toUpperCase()].map((c) => 127397 + c.charCodeAt(0)));

/* ------------------------------------------------------------------------ *
 * API with the bearer session kept in this browser
 * ------------------------------------------------------------------------ */

type Account = { id: string; displayName: string; role: string };
type Session = { accessToken: string; refreshToken: string; account: Account };
type Conversation = { id: string; counterpartName: string; lastMessagePreview: string; unread: boolean };
type Message = { id: string; body: string; mine: boolean; createdAt: string; translation?: string; language?: string };
type CallInfo = { id: string; conversationId: string; status: string; counterpartName: string; incoming: boolean };
type Pass = { url: string; token: string };

const KEY = "theone-call-session";
const noop = () => () => {};

function loadSession(): Session | null {
  try {
    const raw = localStorage.getItem(KEY);
    return raw ? (JSON.parse(raw) as Session) : null;
  } catch {
    return null;
  }
}

function saveSession(session: Session | null) {
  try {
    if (session) localStorage.setItem(KEY, JSON.stringify(session));
    else localStorage.removeItem(KEY);
  } catch {
    /* private mode: the session lasts for this tab only */
  }
}

class ApiError extends Error {
  constructor(public status: number, public code: string) {
    super(code);
  }
}

function useApi(session: Session | null, setSession: (s: Session | null) => void) {
  const ref = useRef(session);
  useEffect(() => {
    ref.current = session;
  }, [session]);

  return useCallback(
    async function api<T>(path: string, init: { method?: string; body?: unknown; auth?: boolean } = {}): Promise<T> {
      const send = (token?: string) =>
        fetch(`/api/v1${path}`, {
          method: init.method ?? (init.body ? "POST" : "GET"),
          headers: {
            "content-type": "application/json",
            ...(token ? { authorization: `Bearer ${token}` } : {}),
          },
          body: init.body ? JSON.stringify(init.body) : undefined,
        });
      const auth = init.auth !== false;
      let response = await send(auth ? ref.current?.accessToken : undefined);
      if (response.status === 401 && auth && ref.current) {
        const refreshed = await fetch("/api/v1/auth/refresh", {
          method: "POST",
          headers: { "content-type": "application/json" },
          body: JSON.stringify({ refreshToken: ref.current.refreshToken }),
        });
        if (refreshed.ok) {
          const tokens = (await refreshed.json()) as Session;
          const next = { ...ref.current, accessToken: tokens.accessToken, refreshToken: tokens.refreshToken };
          ref.current = next;
          setSession(next);
          saveSession(next);
          response = await send(next.accessToken);
        } else {
          setSession(null);
          saveSession(null);
        }
      }
      const data = await response.json().catch(() => ({}));
      if (!response.ok) throw new ApiError(response.status, (data as { code?: string }).code ?? "error");
      return data as T;
    },
    [setSession],
  );
}

/* ------------------------------------------------------------------------ *
 * The app
 * ------------------------------------------------------------------------ */

export function CallApp({ locale }: { locale: Lang }) {
  const t = TEXT[locale];
  // The session lives in this browser; nothing is shown until the page runs
  // here, so the server's empty first render never disagrees with it.
  const [session, setSessionState] = useState<Session | null>(() =>
    typeof window === "undefined" ? null : loadSession(),
  );
  const ready = useSyncExternalStore(noop, () => true, () => false);
  const setSession = useCallback((s: Session | null) => setSessionState(s), []);
  const api = useApi(session, setSession);

  const signIn = (s: Session) => {
    saveSession(s);
    setSession(s);
  };
  const signOut = async () => {
    if (session) await api("/auth/logout", { body: { refreshToken: session.refreshToken } }).catch(() => null);
    saveSession(null);
    setSession(null);
  };

  return (
    <div className="call-ground relative min-h-[100dvh] w-full overflow-hidden text-white [text-shadow:0_1px_2px_rgba(0,37,42,0.3)]">
      <Waves />
      <div className="relative mx-auto flex min-h-[100dvh] w-full max-w-[480px] flex-col px-4 pb-8 pt-8">
        <h1 className="text-center text-[20px] font-semibold tracking-[0.18em] text-white">TheONE CALL</h1>
        {!ready ? null : session ? (
          <Signed t={t} api={api} session={session} signOut={signOut} locale={locale} />
        ) : (
          <SignIn t={t} api={api} onSignedIn={signIn} locale={locale} />
        )}
      </div>
      <style>{`
        .call-ground {
          background: linear-gradient(180deg, #09324a 0%, #0e4757 20%, #165d6f 40%, #4d899a 60%, #b0cbd3 82%, #eef3f5 100%);
          font-family: var(--font-sans), system-ui, sans-serif;
        }
        .call-btn {
          background: linear-gradient(180deg, #23758b, #165d6f);
          border: 1px solid rgba(255,255,255,.45);
          box-shadow: 0 6px 16px rgba(0,37,42,.35);
        }
        .call-field { background: rgba(255,255,255,.96); color: #16242a; box-shadow: 0 3px 10px rgba(0,37,42,.14); }
      `}</style>
    </div>
  );
}

function Waves() {
  const waves = [
    { y: 300, a: 40, o: 0.1 },
    { y: 400, a: 50, o: 0.12 },
    { y: 520, a: 45, o: 0.14 },
    { y: 640, a: 55, o: 0.16 },
    { y: 780, a: 40, o: 0.18 },
  ];
  return (
    <svg className="pointer-events-none absolute inset-0 h-full w-full" viewBox="0 0 400 1000" preserveAspectRatio="none" aria-hidden>
      <defs>
        <radialGradient id="glow" cx="85%" cy="8%" r="45%">
          <stop offset="0" stopColor="#fff" stopOpacity="0.16" />
          <stop offset="1" stopColor="#fff" stopOpacity="0" />
        </radialGradient>
      </defs>
      <rect width="400" height="1000" fill="url(#glow)" />
      {waves.map((w, i) => {
        const d = `M0 ${w.y} C 100 ${w.y - w.a}, 200 ${w.y + w.a}, 400 ${w.y - w.a / 2}`;
        return (
          <g key={i}>
            <path d={`${d} L400 1000 L0 1000 Z`} fill="#fff" fillOpacity={w.o * 0.35} />
            <path d={d} stroke="#fff" strokeOpacity={w.o * 2} strokeWidth="1.2" fill="none" />
          </g>
        );
      })}
    </svg>
  );
}

type Api = ReturnType<typeof useApi>;
type T = (typeof TEXT)[Lang];

/* ------------------------------------------------------------------------ *
 * Sign in: number, code, name
 * ------------------------------------------------------------------------ */

function SignIn({ t, api, onSignedIn, locale }: { t: T; api: Api; onSignedIn: (s: Session) => void; locale: Lang }) {
  const guess = (typeof navigator !== "undefined" && navigator.language.split("-")[1]?.toUpperCase()) || (locale === "de" ? "DE" : "GB");
  // On the German page, Germany unless the browser says Austria or Switzerland.
  const start = locale === "de" && !["AT", "CH"].includes(guess) ? "DE" : guess;
  const [country, setCountry] = useState(COUNTRIES.some(([c]) => c === start) ? start : "DE");
  const [step, setStep] = useState<"phone" | "code" | "name">("phone");
  const [phone, setPhone] = useState("");
  const [code, setCode] = useState("");
  const [name, setName] = useState("");
  const [proof, setProof] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");

  const next = async () => {
    setError("");
    setBusy(true);
    try {
      if (step === "phone") {
        await api("/call/phone/start", { body: { phone, country, locale }, auth: false });
        setStep("code");
      } else if (step === "code") {
        const r = await api<{ needsName?: boolean; proof?: string } & Partial<Session>>("/call/phone/verify", {
          body: { phone, country, code, device: "Browser" },
          auth: false,
        });
        if (r.needsName && r.proof) {
          setProof(r.proof);
          setStep("name");
        } else if (r.accessToken && r.refreshToken && r.account) {
          onSignedIn(r as Session);
        }
      } else {
        const r = await api<Session>("/call/phone/register", {
          body: { proof, displayName: name.trim(), locale, device: "Browser" },
          auth: false,
        });
        onSignedIn(r);
      }
    } catch (e) {
      const code = e instanceof ApiError ? e.code : "";
      setError(code === "code_invalid" ? t.codeWrong : code === "phone_invalid" ? t.phoneWrong : t.error);
    } finally {
      setBusy(false);
    }
  };

  const can =
    step === "phone" ? phone.replace(/\D/g, "").length >= 6 : step === "code" ? code.replace(/\D/g, "").length >= 4 : name.trim().length >= 2;

  return (
    <div className="mt-10 flex flex-col gap-4 text-center">
      <h2 className="text-[26px] font-normal">{step === "phone" ? t.phoneTitle : step === "code" ? t.codeTitle : t.nameTitle}</h2>
      <p className="text-[15px] text-white">{step === "phone" ? t.phoneSub : step === "code" ? t.codeSub : t.nameSub}</p>
      {step === "phone" && (
        <div className="flex gap-2">
          <select
            value={country}
            onChange={(e) => setCountry(e.target.value)}
            className="call-field rounded-xl px-2 py-3 text-[16px]"
            aria-label="Country"
          >
            {COUNTRIES.map(([c, dial]) => (
              <option key={c} value={c}>
                {flag(c)} {dial}
              </option>
            ))}
          </select>
          <input
            className="call-field min-w-0 flex-1 rounded-xl px-4 py-3 text-[17px] outline-none"
            type="tel"
            autoComplete="tel-national"
            inputMode="tel"
            placeholder={t.phone}
            value={phone}
            onChange={(e) => setPhone(e.target.value)}
          />
        </div>
      )}
      {step === "code" && (
        <input
          className="call-field rounded-xl px-4 py-3 text-[17px] tracking-[0.3em] outline-none"
          autoComplete="one-time-code"
          inputMode="numeric"
          placeholder={t.code}
          value={code}
          onChange={(e) => setCode(e.target.value)}
        />
      )}
      {step === "name" && (
        <input
          className="call-field rounded-xl px-4 py-3 text-[17px] outline-none"
          autoComplete="name"
          placeholder={t.name}
          value={name}
          onChange={(e) => setName(e.target.value)}
        />
      )}
      {error && <p className="text-[14px] text-[#ffd0d0]">{error}</p>}
      <button
        className="call-btn rounded-full py-3.5 text-[16px] font-medium disabled:opacity-75"
        disabled={busy || !can}
        onClick={next}
      >
        {busy ? "…" : t.next}
      </button>
      <p className="text-[15px] font-semibold text-white drop-shadow-[0_1px_2px_rgba(0,37,42,0.35)]">{t.free}</p>
    </div>
  );
}

/* ------------------------------------------------------------------------ *
 * Signed in: chats, a chat, calls
 * ------------------------------------------------------------------------ */

function Signed({ t, api, session, signOut, locale }: { t: T; api: Api; session: Session; signOut: () => void; locale: Lang }) {
  const [conversations, setConversations] = useState<Conversation[]>([]);
  const [open, setOpen] = useState<Conversation | null>(null);
  const [newChat, setNewChat] = useState(false);
  const [incoming, setIncoming] = useState<CallInfo | null>(null);
  const [call, setCall] = useState<{ name: string; start?: string; answer?: CallInfo } | null>(null);

  const load = useCallback(async () => {
    const r = await api<{ conversations: Conversation[] }>("/conversations").catch(() => null);
    if (r) setConversations(r.conversations);
  }, [api]);

  useEffect(() => {
    const first = setTimeout(load, 0);
    const timer = setInterval(load, 8000);
    return () => {
      clearTimeout(first);
      clearInterval(timer);
    };
  }, [load]);

  // Calls ring wherever the person is on the page.
  useEffect(() => {
    if (call) return;
    const poll = async () => {
      const r = await api<{ call: CallInfo | null }>("/calls/incoming").catch(() => null);
      setIncoming(r?.call ?? null);
    };
    const first = setTimeout(poll, 0);
    const timer = setInterval(poll, 3000);
    return () => {
      clearTimeout(first);
      clearInterval(timer);
    };
  }, [api, call]);

  if (call) {
    return (
      <CallScreen
        t={t}
        api={api}
        name={call.name}
        conversationId={call.start}
        answer={call.answer}
        onClose={() => {
          setCall(null);
          load();
        }}
      />
    );
  }

  if (incoming) {
    return (
      <Incoming
        t={t}
        call={incoming}
        onAccept={() => {
          setCall({ name: incoming.counterpartName, answer: incoming });
          setIncoming(null);
        }}
        onDecline={async () => {
          await api(`/calls/${incoming.id}/end`, { method: "POST" }).catch(() => null);
          setIncoming(null);
        }}
      />
    );
  }

  if (open) {
    return (
      <Chat
        t={t}
        api={api}
        conversation={open}
        locale={locale}
        onBack={() => {
          setOpen(null);
          load();
        }}
        onCall={() => setCall({ name: open.counterpartName, start: open.id })}
      />
    );
  }

  return (
    <div className="mt-6 flex flex-col gap-3">
      <div className="flex items-center justify-between">
        <h2 className="text-[22px]">{t.chats}</h2>
        <button className="text-[14px] text-white underline" onClick={signOut}>
          {t.signOut}
        </button>
      </div>
      <p className="text-[14px] text-white">{session.account.displayName}</p>
      <button className="call-btn rounded-full py-3 text-[16px] font-medium" onClick={() => setNewChat(true)}>
        {t.newChat}
      </button>
      {newChat && (
        <NewChat
          t={t}
          api={api}
          onOpen={(c) => {
            setNewChat(false);
            setOpen(c);
          }}
        />
      )}
      {conversations.length === 0 && <p className="mt-6 text-center text-[15px] text-white">{t.noChats}</p>}
      <div className="flex flex-col gap-2">
        {conversations.map((c) => (
          <button
            key={c.id}
            onClick={() => setOpen(c)}
            className="flex items-center gap-3 rounded-2xl bg-white/90 px-4 py-3 text-left text-[#16242a] shadow"
          >
            <span className="flex h-10 w-10 items-center justify-center rounded-full bg-[#165d6f] text-white">
              {c.counterpartName.slice(0, 1)}
            </span>
            <span className="min-w-0 flex-1">
              <span className="block text-[16px] font-medium">{c.counterpartName}</span>
              <span className="block truncate text-[13px] text-[#4b5a60]">{c.lastMessagePreview}</span>
            </span>
            {c.unread && <span className="h-2 w-2 rounded-full bg-[#23758b]" />}
          </button>
        ))}
      </div>
    </div>
  );
}

function NewChat({ t, api, onOpen }: { t: T; api: Api; onOpen: (c: Conversation) => void }) {
  const [phone, setPhone] = useState("");
  const [country, setCountry] = useState("DE");
  const [error, setError] = useState("");

  const find = async () => {
    setError("");
    const r = await api<{ contacts: { id: string; displayName: string }[] }>("/call/contacts", {
      body: { numbers: [phone], country },
    }).catch(() => null);
    const person = r?.contacts[0];
    if (!person) {
      setError(t.notFound);
      return;
    }
    const opened = await api<{ conversationId: string }>("/conversations", { body: { counterpartId: person.id } }).catch(() => null);
    if (opened) onOpen({ id: opened.conversationId, counterpartName: person.displayName, lastMessagePreview: "", unread: false });
  };

  return (
    <div className="rounded-2xl bg-white/15 p-3">
      <p className="mb-2 text-[14px] text-white">{t.newChatSub}</p>
      <div className="flex gap-2">
        <select value={country} onChange={(e) => setCountry(e.target.value)} className="call-field rounded-xl px-2 py-2.5" aria-label="Country">
          {COUNTRIES.map(([c, dial]) => (
            <option key={c} value={c}>
              {flag(c)} {dial}
            </option>
          ))}
        </select>
        <input
          className="call-field min-w-0 flex-1 rounded-xl px-3 py-2.5 outline-none"
          type="tel"
          inputMode="tel"
          placeholder={t.phone}
          value={phone}
          onChange={(e) => setPhone(e.target.value)}
        />
        <button className="call-btn rounded-xl px-4" onClick={find}>
          {t.open}
        </button>
      </div>
      {error && <p className="mt-2 text-[14px] text-[#ffd0d0]">{error}</p>}
    </div>
  );
}

function Chat({
  t,
  api,
  conversation,
  locale,
  onBack,
  onCall,
}: {
  t: T;
  api: Api;
  conversation: Conversation;
  locale: Lang;
  onBack: () => void;
  onCall: () => void;
}) {
  const [messages, setMessages] = useState<Message[]>([]);
  const [draft, setDraft] = useState("");
  const [originals, setOriginals] = useState<Set<string>>(new Set());
  const end = useRef<HTMLDivElement>(null);
  const lang = typeof navigator !== "undefined" ? navigator.language : locale;

  const load = useCallback(async () => {
    const r = await api<{ messages: Message[] }>(
      `/conversations/${conversation.id}/messages?lang=${encodeURIComponent(lang)}`,
    ).catch(() => null);
    if (r) setMessages(r.messages);
  }, [api, conversation.id, lang]);

  useEffect(() => {
    const first = setTimeout(load, 0);
    const timer = setInterval(load, 6000);
    return () => {
      clearTimeout(first);
      clearInterval(timer);
    };
  }, [load]);

  useEffect(() => end.current?.scrollIntoView({ behavior: "smooth" }), [messages.length]);

  const send = async () => {
    const body = draft.trim();
    if (!body) return;
    setDraft("");
    const r = await api<{ message: Message }>(`/conversations/${conversation.id}/messages`, { body: { body } }).catch(() => null);
    if (r) setMessages((m) => [...m, r.message]);
    else setDraft(body);
  };

  return (
    <div className="mt-4 flex flex-1 flex-col">
      <div className="flex items-center justify-between gap-2">
        <button className="text-[15px] text-white" onClick={onBack}>
          ‹ {t.back}
        </button>
        <span className="truncate text-[17px] font-medium">{conversation.counterpartName}</span>
        <button className="call-btn rounded-full px-4 py-2 text-[14px]" onClick={onCall}>
          📞 {t.call}
        </button>
      </div>
      <div className="mt-4 flex flex-1 flex-col gap-2 overflow-y-auto rounded-2xl bg-white/10 p-3" style={{ maxHeight: "60dvh" }}>
        {messages.map((m) => {
          const showOriginal = originals.has(m.id);
          const text = m.translation && !showOriginal ? m.translation : m.body;
          return (
            <div key={m.id} className={`flex ${m.mine ? "justify-end" : "justify-start"}`}>
              <div
                className={`max-w-[80%] rounded-2xl px-3.5 py-2.5 text-[15.5px] ${
                  m.mine ? "bg-[#23758b] text-white" : "bg-white/95 text-[#16242a]"
                }`}
              >
                <p className="whitespace-pre-wrap">{text}</p>
                {m.translation && (
                  <button
                    className="mt-1 text-[12px] text-[#165d6f] underline"
                    onClick={() =>
                      setOriginals((s) => {
                        const n = new Set(s);
                        if (n.has(m.id)) n.delete(m.id);
                        else n.add(m.id);
                        return n;
                      })
                    }
                  >
                    🌐 {showOriginal ? t.showTranslation : `${t.translated} · ${t.original}`}
                  </button>
                )}
              </div>
            </div>
          );
        })}
        <div ref={end} />
      </div>
      <div className="mt-3 flex gap-2">
        <input
          className="call-field min-w-0 flex-1 rounded-full px-4 py-3 outline-none"
          placeholder={t.message}
          value={draft}
          onChange={(e) => setDraft(e.target.value)}
          onKeyDown={(e) => e.key === "Enter" && send()}
        />
        <button className="call-btn rounded-full px-5" onClick={send} aria-label={t.send}>
          ↑
        </button>
      </div>
    </div>
  );
}

/* ------------------------------------------------------------------------ *
 * Calls
 * ------------------------------------------------------------------------ */

function Avatar({ name }: { name: string }) {
  return (
    <div className="mx-auto mt-8 flex h-[120px] w-[120px] items-center justify-center rounded-full border border-white/35 bg-white/15 text-[48px] font-light shadow-xl">
      {name.slice(0, 1)}
    </div>
  );
}

function Incoming({ t, call, onAccept, onDecline }: { t: T; call: CallInfo; onAccept: () => void; onDecline: () => void }) {
  // A soft ring while the call waits, where the browser allows sound.
  useEffect(() => {
    let ctx: AudioContext | null = null;
    let timer: ReturnType<typeof setInterval> | null = null;
    try {
      ctx = new AudioContext();
      const ring = () => {
        if (!ctx) return;
        const osc = ctx.createOscillator();
        const gain = ctx.createGain();
        osc.frequency.value = 520;
        gain.gain.setValueAtTime(0.0001, ctx.currentTime);
        gain.gain.exponentialRampToValueAtTime(0.15, ctx.currentTime + 0.05);
        gain.gain.exponentialRampToValueAtTime(0.0001, ctx.currentTime + 0.9);
        osc.connect(gain).connect(ctx.destination);
        osc.start();
        osc.stop(ctx.currentTime + 1);
      };
      ring();
      timer = setInterval(ring, 2000);
    } catch {
      /* no sound allowed yet */
    }
    return () => {
      if (timer) clearInterval(timer);
      ctx?.close().catch(() => null);
    };
  }, []);

  return (
    <div className="mt-6 flex flex-1 flex-col items-center text-center">
      <Avatar name={call.counterpartName} />
      <p className="mt-5 text-[30px]">{call.counterpartName}</p>
      <p className="mt-1 text-[22px] font-medium text-white">{t.callingYou}</p>
      <div className="mt-auto flex gap-20 pb-10">
        <button aria-label={t.decline} onClick={onDecline} className="flex h-[76px] w-[76px] items-center justify-center rounded-full bg-[#dc4040] text-[28px] shadow-lg">
          ✕
        </button>
        <button aria-label={t.accept} onClick={onAccept} className="flex h-[76px] w-[76px] items-center justify-center rounded-full bg-[#33b366] text-[28px] shadow-lg">
          📞
        </button>
      </div>
    </div>
  );
}

function CallScreen({
  t,
  api,
  name,
  conversationId,
  answer,
  onClose,
}: {
  t: T;
  api: Api;
  name: string;
  conversationId?: string;
  answer?: CallInfo;
  onClose: () => void;
}) {
  const [status, setStatus] = useState<string>(t.connecting);
  const [connectedAt, setConnectedAt] = useState<number | null>(null);
  const [now, setNow] = useState(0);
  const [muted, setMuted] = useState(false);
  const room = useRef<Room | null>(null);
  const callId = useRef<string | null>(answer?.id ?? null);
  const audio = useRef<HTMLDivElement>(null);
  const finished = useRef(false);

  const finish = useCallback(
    async (reason: string) => {
      if (finished.current) return;
      finished.current = true;
      setStatus(reason);
      await room.current?.disconnect();
      setTimeout(onClose, 1500);
    },
    [onClose],
  );

  useEffect(() => {
    let watch: ReturnType<typeof setInterval> | null = null;
    const join = async (pass: Pass) => {
      const r = new Room();
      room.current = r;
      r.on(RoomEvent.TrackSubscribed, (track: RemoteTrack) => {
        if (track.kind === Track.Kind.Audio) {
          const el = track.attach();
          audio.current?.appendChild(el);
        }
      });
      await r.connect(pass.url, pass.token);
      await r.localParticipant.setMicrophoneEnabled(true);
    };
    (async () => {
      try {
        if (answer) {
          const r = await api<{ pass: Pass }>(`/calls/${answer.id}/accept`, { method: "POST" });
          await join(r.pass);
          setStatus("");
          setConnectedAt(Date.now());
        } else if (conversationId) {
          const r = await api<{ call: CallInfo; pass: Pass }>("/calls", { body: { conversationId } });
          callId.current = r.call.id;
          setStatus(t.ringing);
          await join(r.pass);
        }
        watch = setInterval(async () => {
          if (!callId.current) return;
          const r = await api<{ call: CallInfo }>(`/calls/${callId.current}`).catch(() => null);
          const s = r?.call.status;
          if (s === "active") {
            setStatus("");
            setConnectedAt((c) => c ?? Date.now());
          } else if (s === "declined") finish(t.declined);
          else if (s === "missed") finish(t.noAnswer);
          else if (s === "ended") finish(t.ended);
        }, 1500);
      } catch (e) {
        finish(e instanceof ApiError && e.code === "busy" ? t.busy : t.failed);
      }
    })();
    const tick = setInterval(() => setNow(Date.now()), 1000);
    return () => {
      if (watch) clearInterval(watch);
      clearInterval(tick);
      room.current?.disconnect();
    };
    // Runs once per call.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  const hangUp = async () => {
    if (callId.current) await api(`/calls/${callId.current}/end`, { method: "POST" }).catch(() => null);
    finish(t.ended);
  };

  const toggleMute = async () => {
    const next = !muted;
    setMuted(next);
    await room.current?.localParticipant.setMicrophoneEnabled(!next);
  };

  const seconds = connectedAt && now > connectedAt ? Math.floor((now - connectedAt) / 1000) : 0;
  const timer = `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, "0")}`;

  return (
    <div className="mt-6 flex flex-1 flex-col items-center text-center">
      <Avatar name={name} />
      <p className="mt-5 text-[28px]">{name}</p>
      <p className="mt-1 text-[24px] font-medium tabular-nums text-white">{status || timer}</p>
      <div ref={audio} className="hidden" />
      <div className="mt-auto flex flex-col items-center gap-8 pb-10">
        <button
          onClick={toggleMute}
          className={`flex h-[66px] w-[66px] items-center justify-center rounded-full text-[22px] ${muted ? "bg-[#23758b] text-white" : "bg-white/85 text-[#165d6f]"}`}
          aria-label={muted ? t.unmute : t.mute}
        >
          {muted ? "🔇" : "🎙"}
        </button>
        <button
          onClick={hangUp}
          aria-label={t.hangUp}
          className="flex h-[76px] w-[76px] items-center justify-center rounded-full bg-[#dc4040] text-[28px] shadow-lg"
        >
          ✕
        </button>
      </div>
    </div>
  );
}
