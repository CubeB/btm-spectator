// Spectator: a player whose last unit is gone sees the whole battle, until the match ends.
//
// btm calls once_a_second in every 30th tick (the hook GameFrame, phase 0). It reads the match and asks for changes with Send, which
// btm makes in this order, right after the call and before anything else of the match goes on. Every machine of a match does the same.
//
// What a player sees is two things in btm (specs/los_radar.md): a bit for each cell of the map that the player has been shown
// ("mapped"), and a count for each cell of the sights on it ("explored"). There is no change that sets one player's counts, but
// LOS_RADAR_RECALCULATE makes them all 1 while line of sight is off, for each player whose type is 1 to 3. So for one step line of
// sight is off and the others have the type 0, which keeps their counts as they are.
//
// btm draws a unit under water only for its owner or for a player with sonar there. LOS_RADAR_SET_FULL_SENSORS puts every unit on a
// player's radar and sonar, and no jammer hides one, and LOS_RADAR_SET_SEE_CLOAKED draws cloaked units as their
// owner sees them. A player gets both on going out and loses them on having units again.
//
// btm's view tells a player little of another player's unit: no kills, for a commander no health, and for one under water not even its type. Nor can a client script read what
// another mod keeps. So while somebody is out, the store also has a row for each unit, which marks.lua shows to the player who is out.

typedef unsigned char u8;
typedef unsigned short u16;
typedef unsigned int u32;

#define HOOKS(name) __attribute__((import_module("hooks"), import_name(name)))
HOOKS("Send") extern int hooks_send(const void *effect, int size);
HOOKS("Self") extern int hooks_self(void);
HOOKS("FindMod") extern int hooks_find_mod(const char *name);
HOOKS("Store") extern const u8 *hooks_store(int mod);
HOOKS("StoreSize") extern int hooks_store_size(int mod);
HOOKS("StoreWrite") extern int hooks_store_write(int offset, const void *src, int size);

// The words btm writes before each call: the addresses of the game's record and of the block that refs count from. The others are
// not used here, but a handler module has to have them.
#define WORD __attribute__((visibility("default"), used)) volatile u32
WORD g_game;
WORD g_simGlobals;
WORD g_extTdf;
WORD g_blockBase;
WORD g_modRegion;

// The record layout, version 1 ("requires": {"layout": 1}).
enum {
  GAME_PLAYERS = 7011,
  GAME_EYE_COUNT = 82551,
  GAME_EYES = 82555,
  GAME_MAP_FLAGS = 82561,
  GAME_UNIT_COUNT = 82769, // how many records there are, the first of which is no unit
  GAME_UNITS = 82775,
  PLAYER_SIZE = 331,
  PLAYER_ACTIVE = 0,
  PLAYER_INFO = 39,
  PLAYER_TYPE = 115, // 1 a person, 2 the computer, 3 a person elsewhere
  PLAYER_UNITS_CREATED = 320,
  PLAYER_UNIT_COUNT = 324,
  INFO_KIND = 148,
  EYE_SIZE = 36, // its first word is the ref of its player
  MAPPING = 1,   // of the map flags: the map is black until it is explored
  SIGHT = 2,     // of the map flags: line of sight is on
  UNIT_SIZE = 280,
  UNIT_TYPE = 166,
  UNIT_KILLS = 184,
  UNIT_HEALTH = 264,
  UNIT_FLAGS = 272,
  ALIVE = 0x10000000,
};

// Factory roulette (HectorBailey/btm-factory-roulette, 0.11.0) keeps a word for each unit that says what was rolled for it, and another
// with how many units a builder has built. The size of its store stands for the version: with another one its rolls are not read.
enum {
  ROULETTE_STORE = 176128,
  ROULETTE_ROLLS = 28672,
  ROULETTE_BUILT = 126976,
  ROULETTE_UNITS = 6144,
  ROULETTE_BUILDER = 15, // of the low 4 bits of a roll
};

enum { RECALCULATE = 133, SHARE_MAP = 136, SET_MODE = 139, SET_TYPE = 198, SET_FULL_SENSORS = 65539, SET_SEE_CLOAKED = 65540 };

typedef struct __attribute__((packed)) { u32 v; } any32;
typedef struct __attribute__((packed)) { u16 v; } any16;
static u32 r32(u32 at) { return ((const any32 *)at)->v; }
static u32 r16(u32 at) { return ((const any16 *)at)->v; }
static u32 r8(u32 at) { return *(const u8 *)at; }

static u32 player_at(int p) { return g_game + GAME_PLAYERS + PLAYER_SIZE * (u32)p; }

static void recalculate(void) {
  u32 e[2] = {RECALCULATE, 0};
  hooks_send(e, sizeof e);
}
static void share_map(int from, int to) {
  u32 e[3] = {SHARE_MAP, (u32)from, (u32)to};
  hooks_send(e, sizeof e);
}
static void set_mode(u32 clear, u32 set) {
  u32 e[3] = {SET_MODE, clear, set};
  hooks_send(e, sizeof e);
}
static void set_type(int player, u32 type) {
  u32 e[4] = {SET_TYPE, 0, (u32)player, type};
  hooks_send(e, sizeof e);
}

static void set_sees_all(int player, u32 on) {
  u32 e[4] = {SET_FULL_SENSORS, 0, (u32)player, on};
  hooks_send(e, sizeof e);
  e[0] = SET_SEE_CLOAKED;
  hooks_send(e, sizeof e);
}

// The players who have an eye: the sight that a dead unit leaves for two seconds. Its end takes 1 from the counts under it.
static u32 with_eyes(void) {
  u32 players = 0, eyes = g_blockBase + r32(g_game + GAME_EYES);
  int n = (int)r32(g_game + GAME_EYE_COUNT);
  for (int i = 0; i < n && i < 20; i++) {
    u32 owner = g_blockBase + r32(eyes + EYE_SIZE * (u32)i);
    for (int p = 0; p < 10; p++) {
      if (owner == player_at(p)) players |= 1u << p;
    }
  }
  return players;
}

// Puts the whole map in sight of the players `who`, and of nobody else. 0 when it can't be done without a trace.
static int open_sight(u32 who, u32 playing) {
  u32 types[10], kinds[10];
  for (int p = 0; p < 10; p++) {
    if (!((playing & ~who) >> p & 1)) continue;
    u32 info = r32(player_at(p) + PLAYER_INFO);
    types[p] = r8(player_at(p) + PLAYER_TYPE);
    kinds[p] = info ? r8(g_blockBase + info + INFO_KIND) : types[p];
    // a type other than 3 is written to the kind too, so another kind than the type could not be put back
    if (types[p] != 3 && kinds[p] != types[p]) return 0;
  }
  for (int p = 0; p < 10; p++) {
    if ((playing & ~who) >> p & 1) set_type(p, 0);
  }
  set_mode(SIGHT, 0);
  recalculate();
  set_mode(0, SIGHT);
  for (int p = 0; p < 10; p++) {
    if (!((playing & ~who) >> p & 1)) continue;
    if (kinds[p] != types[p]) set_type(p, kinds[p]);
    set_type(p, types[p]);
  }
  return 1;
}

// The store: this, then a row for each unit by its number. marks.lua reads both.
typedef struct {
  u32 open;     // the players whose sight is open
  u32 settle;   // 1 while everyone's sight has to be worked out again
  u32 out;      // the players who are out
  u32 roulette; // 1 when the rows have Factory roulette's rolls
} State;

typedef struct {
  u32 roll;   // Factory roulette's word for the unit, 0 for none
  u16 count;  // its kills, or for a rolled builder what it has built
  u16 health; // signed
  u16 type;   // btm doesn't tell a player the type of a unit under water
  u16 unused;
} Row;

enum { ROWS = 6144, BLOCK = 32 }; // mod.json's "store" is sizeof(State) + ROWS * sizeof(Row)

static void write_rows(const u8 *store, const u8 *roulette) {
  int n = (int)r16(g_game + GAME_UNIT_COUNT);
  u32 units = g_blockBase + r32(g_game + GAME_UNITS);
  if (n > ROWS) n = ROWS;
  for (int from = 0; from < n; from += BLOCK) {
    Row rows[BLOCK];
    const Row *was = (const Row *)(store + sizeof(State)) + from;
    int changed = 0;
    for (int i = 0; i < BLOCK; i++) {
      u32 roll = 0, count = 0, health = 0, type = 0, id = (u32)(from + i), at = units + UNIT_SIZE * id;
      if (id > 0 && (int)id < n && r16(at + UNIT_TYPE) != 0 && (r32(at + UNIT_FLAGS) & ALIVE)) {
        type = r16(at + UNIT_TYPE);
        count = r16(at + UNIT_KILLS);
        health = r16(at + UNIT_HEALTH);
        if (roulette && id < ROULETTE_UNITS) {
          roll = r32((u32)roulette + ROULETTE_ROLLS + 4 * id);
          if (roll != 0 && (roll & 15) == ROULETTE_BUILDER) {
            count = r32((u32)roulette + ROULETTE_BUILT + 4 * id);
            if (count > 65535) count = 65535;
          }
        }
      }
      rows[i].roll = roll;
      rows[i].count = (u16)count;
      rows[i].health = (u16)health;
      rows[i].type = (u16)type;
      rows[i].unused = 0;
      if (was[i].roll != roll || was[i].count != count || was[i].health != health || was[i].type != type) changed = 1;
    }
    // a write has btm work out the digest of the whole store again, so what is the same is left
    if (changed) hooks_store_write((int)sizeof(State) + from * (int)sizeof(Row), rows, sizeof rows);
  }
}

__attribute__((visibility("default"))) int once_a_second(int hook, const u32 *args, int count, const u32 *current, u32 *out) {
  (void)hook, (void)args, (void)count, (void)current, (void)out;
  u32 playing = 0, alive = 0, dead = 0;
  for (int p = 0; p < 10; p++) {
    u32 at = player_at(p), type = r8(at + PLAYER_TYPE);
    if (r32(at + PLAYER_ACTIVE) == 0 || type < 1 || type > 3) continue;
    playing |= 1u << p;
    if (r16(at + PLAYER_UNIT_COUNT) != 0) alive |= 1u << p;
    else if (type != 2 && r32(at + PLAYER_UNITS_CREATED) != 0) dead |= 1u << p;
  }

  const u8 *store = hooks_store(hooks_self());
  State was = {r32((u32)store), r32((u32)store + 4), r32((u32)store + 8), r32((u32)store + 12)}, is = was;
  u32 flags = r16(g_game + GAME_MAP_FLAGS);
  if (flags & SIGHT) {
    u32 eyes = with_eyes();
    // a player who has units again, by another mod, sees with them alone. The recalculation leaves out the eyes, whose end would
    // then take too much away, so it is made again until there are none
    if ((is.open & alive) || is.settle) {
      recalculate();
      is.open = 0;
      is.settle = eyes != 0;
    }
    u32 ready = dead & ~eyes;
    if ((ready & ~is.open) && open_sight(ready, playing)) is.open = ready;
  }
  is.out = dead;
  for (int p = 0; p < 10; p++) {
    if ((is.out ^ was.out) >> p & 1) set_sees_all(p, is.out >> p & 1);
  }
  if (dead) {
    int mod = hooks_find_mod("Factory roulette");
    const u8 *roulette = mod >= 0 && hooks_store_size(mod) == ROULETTE_STORE ? hooks_store(mod) : 0;
    is.roulette = roulette != 0;
    write_rows(store, roulette);
  }
  if (is.open != was.open || is.settle != was.settle || is.out != was.out || is.roulette != was.roulette) hooks_store_write(0, &is, sizeof is);

  // where the players who still play have been, the first one who is out gets from them, and the others from that one
  if (flags & MAPPING) {
    int first = -1;
    for (int d = 0; d < 10; d++) {
      if (!(dead >> d & 1)) continue;
      if (first >= 0) {
        share_map(first, d);
        continue;
      }
      first = d;
      for (int p = 0; p < 10; p++) {
        if (alive >> p & 1) share_map(p, d);
      }
    }
  }
  return 0;
}
