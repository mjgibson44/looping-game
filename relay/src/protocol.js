// What the relay and the app agree on, beside the frames described in index.js.

/** Close codes the relay gives (4000 and up are free for applications). */
export const closeCodes = { replaced: 4000, full: 4001, opponentLeft: 4002, silent: 4003, tooFast: 4008 };

/**
 * The app's ping, spelled exactly as it sends it (`Relay.ping` in LoopingGame/Core/Relay), and
 * the answer. Cloudflare gives this answer itself, without waking the room and at no charge.
 */
export const PING = '{"t":"ping"}';
export const PONG = '{"t":"pong"}';

/** A party room or a duel group in an address. */
export const ROOM = /^[A-Za-z0-9_-]{1,64}$/;
/** A player's id. */
export const PLAYER = /^[^\s\p{Cc}]{1,128}$/u;

export const defaults = {
  /** Players in a party room. The app's `PartyRules.maxPlayers`. */
  roomSize: 16,
  /** Characters in one frame. A match in progress, sent to a player who joins late, is the largest. */
  maxFrame: 256 * 1024,
  /** A phone that has sent nothing for this long has gone. The app pings every 3 seconds. */
  silentAfter: 10_000,
  /**
   * A room looks for silent phones when the one heard from longest ago would have been silent
   * too long, and this much later. With every phone pinging, that is a look every 7 to 10
   * seconds, and a phone that has gone is found half a second after its 10 are up.
   */
  sweepSlack: 500,
  /**
   * Frames a socket may send: this many at once, refilled at `ratePerSecond`. A phone that comes
   * back to a long match sends its results again and, as host, the match to every player: under
   * a hundred frames at once. Pings are not counted.
   */
  burst: 240,
  ratePerSecond: 60,
};

/** The settings, with any that the Worker's variables override (the tests shorten the waits). */
export function settings(env = {}) {
  const number = (value, fallback) => {
    const parsed = Number(value);
    return value !== undefined && value !== '' && Number.isFinite(parsed) && parsed > 0 ? parsed : fallback;
  };
  return {
    roomSize: number(env.ROOM_SIZE, defaults.roomSize),
    maxFrame: number(env.MAX_FRAME, defaults.maxFrame),
    silentAfter: number(env.SILENT_AFTER_MS, defaults.silentAfter),
    sweepSlack: number(env.SWEEP_SLACK_MS, defaults.sweepSlack),
    burst: number(env.BURST, defaults.burst),
    ratePerSecond: number(env.RATE_PER_SECOND, defaults.ratePerSecond),
  };
}
