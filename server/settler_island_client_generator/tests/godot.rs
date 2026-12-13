//! Runs the generated GDScript client in a headless Godot: a JSON round trip of sample messages, a
//! short game against a real server, the game project in `game/` playing a full game (once
//! through `GameState`, once through mouse clicks on its main scene), its board placing corners and
//! sending the clicked action, `GameState` after a dropped act, and the HUD's discard dialog and event log.
//! Each project is copied and imported once per test binary. Skipped with a notice when no Godot binary
//! is found, or a panic when `SETTLER_REQUIRE_GODOT=1`; the binary is `$SETTLER_GODOT` or
//! `$HOME/Software/godot/godot`.

use std::collections::BTreeSet;
use std::fs::{self, File};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::{Arc, OnceLock};
use std::time::{Duration, Instant};

use schemars::{schema_for, JsonSchema};
use serde_json::{json, Value};
use settler_island_bot::{create_bot, play_game, Difficulty};
use settler_island_client_generator::{default_client_directory, API_DIRECTORY};
use settler_island_game::{
    replay, Action, Commodity, CommodityCounts, CornerId, DevelopmentCard, DieFace, EdgeId, Event,
    Game, GameError, GameSettings, IslandId, OwedLode, Phase, Port, ProgressCard, ProgressTarget,
    Resource, ResourceCounts, Resume, RuleOptions, Ruleset, Scenario, TileId, TileKind, Track,
    Watchfire,
};
use settler_island_protocol::{
    AwayPolicy, ClientMessage, ClockKind, ErrorCode, LobbyDetails, LobbyId, LobbyInfo,
    LobbySummary, PublicId, SeatClock, SeatOccupant, ServerLimit, ServerMessage, User, UserKind,
};
use settler_island_server::{
    serve, Config, GameId, GameStore, KeycloakConfig, MemoryIdentityStore, MemoryStore, NewGame,
    SessionSecret, StoreError, StoredGame,
};

const GODOT_TIMEOUT: Duration = Duration::from_secs(240);

fn godot_binary() -> Option<PathBuf> {
    let path = std::env::var_os("SETTLER_GODOT")
        .map(PathBuf::from)
        .or_else(|| {
            std::env::var_os("HOME").map(|home| Path::new(&home).join("Software/godot/godot"))
        })
        .unwrap_or_default();
    if path.is_file() {
        return Some(path);
    }
    // A gate that must cover the game client sets this, so a missing binary cannot pass silently.
    let required = std::env::var("SETTLER_REQUIRE_GODOT").is_ok_and(|value| value == "1");
    assert!(
        !required,
        "SETTLER_REQUIRE_GODOT=1 but there is no Godot binary at {}",
        path.display()
    );
    println!(
        "notice: no Godot binary at {}, skipping the headless Godot test",
        path.display()
    );
    None
}

#[derive(Clone, Copy)]
enum Project {
    /// `game_tests/` with the generated API only.
    Api,
    /// The game project `game/` plus every script of `game_tests/`.
    Game,
}

impl Project {
    fn name(self) -> &'static str {
        match self {
            Project::Api => "api",
            Project::Game => "game",
        }
    }
}

/// A prepared and imported project, built once per test binary and shared by all tests, which
/// give every run its own Godot home.
fn project_root(godot: &Path, project: Project) -> &'static Path {
    static API: OnceLock<PathBuf> = OnceLock::new();
    static GAME: OnceLock<PathBuf> = OnceLock::new();
    let cell = match project {
        Project::Api => &API,
        Project::Game => &GAME,
    };
    cell.get_or_init(|| {
        let root = fresh_root(project.name());
        match project {
            Project::Api => prepare_test_project(&root),
            Project::Game => prepare_game_project(&root),
        }
        run_godot(godot, &root, &root.join("import-home"), &["--import"]);
        root
    })
}

/// An empty directory; the project goes into `project/`.
fn fresh_root(name: &str) -> PathBuf {
    let root = Path::new(env!("CARGO_TARGET_TMPDIR")).join(format!("godot-{name}"));
    if root.exists() {
        fs::remove_dir_all(&root).unwrap();
    }
    fs::create_dir_all(&root).unwrap();
    root
}

fn prepare_test_project(root: &Path) {
    let project = root.join("project");
    let api = project.join("settler_island_api");
    fs::create_dir_all(&api).unwrap();
    let game = default_client_directory();
    copy_sources(&tests_directory(), &project);
    copy_sources(&game.join(API_DIRECTORY), &api);
}

fn prepare_game_project(root: &Path) {
    let project = root.join("project");
    copy_tree(&default_client_directory(), &project, false);
    for entry in fs::read_dir(tests_directory()).unwrap() {
        let path = entry.unwrap().path();
        // The test project's own project.godot must not replace the game's.
        if path.extension().is_some_and(|extension| extension == "gd") {
            fs::copy(&path, project.join(path.file_name().unwrap())).unwrap();
        }
    }
}

/// The Godot test scripts `game_tests/`, next to the game project.
fn tests_directory() -> PathBuf {
    default_client_directory().join("..").join("game_tests")
}

fn copy_sources(from: &Path, to: &Path) {
    for entry in fs::read_dir(from).unwrap() {
        let path = entry.unwrap().path();
        let is_source = path
            .extension()
            .is_some_and(|extension| extension == "gd" || extension == "godot");
        if is_source {
            fs::copy(&path, to.join(path.file_name().unwrap())).unwrap();
        }
    }
}

/// Copies a Godot project; the editor cache `.godot/` belongs to the checkout, so it is kept only
/// when copying an already imported project.
fn copy_tree(from: &Path, to: &Path, keep_cache: bool) {
    fs::create_dir_all(to).unwrap();
    for entry in fs::read_dir(from).unwrap() {
        let path = entry.unwrap().path();
        let name = path.file_name().unwrap();
        if name == ".godot" && !keep_cache {
            continue;
        }
        if path.is_dir() {
            copy_tree(&path, &to.join(name), keep_cache);
            continue;
        }
        fs::copy(&path, to.join(name)).unwrap();
    }
}

/// Runs Godot headless on `root/project` with its data and config in `home`; returns stdout plus stderr.
fn run_godot(godot: &Path, root: &Path, home: &Path, arguments: &[&str]) -> String {
    fs::create_dir_all(home).unwrap();
    let log = home.join("godot.log");
    let output = File::create(&log).unwrap();
    let mut command = Command::new(godot);
    // A windowed run (screenshots through SETTLER_SHOTS) goes to the left monitor.
    if std::env::var_os("SETTLER_SHOTS").is_none() || !arguments.contains(&"-s") {
        command.arg("--headless");
    } else {
        command.args(["--position", "200,200"]);
    }
    let mut child = command
        .arg("--path")
        .arg(root.join("project"))
        .args(arguments)
        .env("XDG_DATA_HOME", home)
        .env("XDG_CONFIG_HOME", home)
        .env("XDG_CACHE_HOME", home)
        .stdin(Stdio::null())
        .stdout(output.try_clone().unwrap())
        .stderr(output)
        .spawn()
        .unwrap();
    let started = Instant::now();
    let status = loop {
        if let Some(status) = child.try_wait().unwrap() {
            break Some(status);
        }
        if started.elapsed() > GODOT_TIMEOUT {
            // Kills exactly the Godot process this test spawned.
            child.kill().unwrap();
            child.wait().unwrap();
            break None;
        }
        std::thread::sleep(Duration::from_millis(50));
    };
    let text = fs::read_to_string(&log).unwrap();
    let Some(status) = status else {
        panic!("godot {arguments:?} timed out:\n{text}");
    };
    let errors: Vec<&str> = text
        .lines()
        .filter(|line| line.contains("SCRIPT ERROR") || line.trim_start().starts_with("ERROR"))
        .collect();
    assert!(
        status.success() && errors.is_empty(),
        "godot {arguments:?} failed ({status}):\n{text}"
    );
    text
}

/// Runs one test script of `project` in a Godot home of its own and checks that the output has
/// `marker`.
fn run_script(godot: &Path, project: Project, script: &str, argument: &str, marker: &str) {
    run_script_with(godot, project, script, &[argument], marker);
}

/// `run_script` with several arguments; the home is named after all of them, so one script can run twice.
fn run_script_with(godot: &Path, project: Project, script: &str, arguments: &[&str], marker: &str) {
    let root = project_root(godot, project);
    let home = root
        .join("homes")
        .join(script)
        .join(arguments[1..].join("-"));
    let mut command = vec!["-s", script, "--"];
    command.extend(arguments);
    let output = run_godot(godot, root, &home, &command);
    assert!(output.contains(marker), "{output}");
}

fn user(id: &str, name: &str) -> User {
    User {
        id: PublicId(id.to_string()),
        name: name.to_string(),
        kind: UserKind::Guest,
    }
}

fn to_json<T: serde::Serialize>(value: &T) -> Value {
    serde_json::to_value(value).unwrap()
}

/// The `type` tag of every variant of the internally tagged enum `T`, read from its schema, so a new Rust variant
/// is noticed here without a hand-kept list.
fn variant_names<T: JsonSchema>() -> BTreeSet<String> {
    let schema = to_json(&schema_for!(T));
    let variants = schema["oneOf"].as_array().expect("tagged enum schema");
    variants
        .iter()
        .map(|variant| {
            let tag = &variant["properties"]["type"];
            tag["const"].as_str().expect("tag constant").to_string()
        })
        .collect()
}

/// Fails when a variant of `T` has no sample in `samples`.
fn assert_covers<T: JsonSchema>(samples: &[Value]) {
    let present: BTreeSet<String> = samples
        .iter()
        .filter_map(|sample| sample["type"].as_str().map(str::to_string))
        .collect();
    let missing: Vec<_> = variant_names::<T>().difference(&present).cloned().collect();
    assert!(
        missing.is_empty(),
        "{} has no sample for {missing:?}; add one to the fixtures",
        std::any::type_name::<T>()
    );
}

/// One error code per variant: the unit variants are decoded from their schema names, so a new one is sampled
/// without an edit here.
fn error_code_samples() -> Vec<ErrorCode> {
    variant_names::<ErrorCode>()
        .into_iter()
        .map(|name| match name.as_str() {
            "LimitReached" => ErrorCode::LimitReached {
                limit: ServerLimit::ConnectionsPerIp,
            },
            "Game" => ErrorCode::Game {
                error: GameError::NotYourTurn,
            },
            _ => serde_json::from_value(json!({ "type": name })).expect("unit error code"),
        })
        .collect()
}

fn event_samples() -> Vec<Event> {
    let cards = ResourceCounts::new([1, 0, 2, 0, 1]);
    let one_brick = ResourceCounts::new([1, 0, 0, 0, 0]);
    let one_lumber = ResourceCounts::new([0, 1, 0, 0, 0]);
    vec![
        Event::SettlementPlaced {
            seat: 0,
            corner: CornerId(4),
        },
        Event::RoadPlaced {
            seat: 1,
            edge: EdgeId(7),
        },
        Event::CityBuilt {
            seat: 2,
            corner: CornerId(9),
        },
        Event::ShipBuilt {
            seat: 1,
            edge: EdgeId(140),
        },
        Event::ShipMoved {
            seat: 2,
            from: EdgeId(140),
            to: EdgeId(141),
        },
        Event::ShipStranded {
            seat: 2,
            edge: EdgeId(141),
        },
        Event::LandfallEarned {
            seat: 3,
            island: IslandId(57),
        },
        Event::TileCharted {
            tile: TileId(48),
            kind: TileKind::Land,
            resource: Some(Resource::Ore),
            number: Some(9),
            finder: 1,
            harvest: Some(Resource::Ore),
        },
        Event::TileCharted {
            tile: TileId(49),
            kind: TileKind::Sea,
            resource: None,
            number: None,
            finder: 2,
            harvest: None,
        },
        Event::DiceRolled {
            seat: 3,
            first: 3,
            second: 4,
        },
        Event::ResourcesProduced {
            seat: 0,
            resources: cards,
            commodities: CommodityCounts::EMPTY,
        },
        Event::ResourcesPaid {
            seat: 1,
            resources: cards,
        },
        Event::RobberMoved {
            seat: 2,
            tile: TileId(5),
        },
        Event::CorsairMoved {
            seat: 1,
            tile: TileId(60),
            victim: Some(2),
        },
        Event::CorsairMoved {
            seat: 0,
            tile: TileId(61),
            victim: None,
        },
        Event::LodeChosen {
            seat: 2,
            resources: cards,
        },
        Event::CardsDiscarded {
            seat: 3,
            resources: cards,
            commodities: CommodityCounts::EMPTY,
        },
        Event::ResourceStolen {
            thief: 0,
            victim: 1,
            resource: Some(Resource::Ore),
            commodity: None,
        },
        Event::ResourceStolen {
            thief: 2,
            victim: 3,
            resource: None,
            commodity: None,
        },
        Event::BankTraded {
            seat: 1,
            gave: ResourceCounts::new([4, 0, 0, 0, 0]),
            received: ResourceCounts::new([0, 0, 0, 0, 1]),
            gave_commodities: CommodityCounts::EMPTY,
            received_commodities: CommodityCounts::EMPTY,
        },
        Event::TradeOffered {
            seat: 0,
            give: one_brick,
            receive: one_lumber,
            to: None,
            give_commodities: CommodityCounts::EMPTY,
            receive_commodities: CommodityCounts::EMPTY,
        },
        Event::TradeOffered {
            seat: 0,
            give: one_brick,
            receive: one_lumber,
            to: Some(1),
            give_commodities: CommodityCounts::EMPTY,
            receive_commodities: CommodityCounts::EMPTY,
        },
        Event::TradeAnswered {
            seat: 2,
            accepted: true,
        },
        Event::TradeCompleted {
            seat: 0,
            with: 2,
            gave: one_brick,
            received: one_lumber,
            gave_commodities: CommodityCounts::EMPTY,
            received_commodities: CommodityCounts::EMPTY,
        },
        Event::TradeCancelled { seat: 0 },
        Event::DevelopmentCardBought {
            seat: 1,
            card: Some(DevelopmentCard::Monopoly),
        },
        Event::DevelopmentCardBought {
            seat: 2,
            card: None,
        },
        Event::DevelopmentCardPlayed {
            seat: 3,
            card: DevelopmentCard::YearOfPlenty,
        },
        Event::MonopolyTaken {
            seat: 3,
            resource: Resource::Wheat,
            amount: 5,
        },
        Event::YearOfPlentyTaken {
            seat: 1,
            resources: ResourceCounts::new([0, 1, 0, 1, 0]),
        },
        Event::LongestRoadChanged {
            holder: Some(2),
            length: 6,
        },
        Event::LongestRoadChanged {
            holder: None,
            length: 0,
        },
        Event::LargestArmyChanged {
            holder: Some(1),
            knights: 3,
        },
        Event::LargestArmyChanged {
            holder: None,
            knights: 0,
        },
        Event::HarbourMasterChanged { seat: Some(2) },
        Event::HarbourMasterChanged { seat: None },
        Event::PhaseChanged {
            phase: Phase::RoadBuilding {
                roads_left: 2,
                resume: Resume::Main,
            },
        },
        Event::PhaseChanged {
            phase: Phase::ChooseLode {
                owed: vec![OwedLode { seat: 1, cards: 2 }],
            },
        },
        Event::TurnStarted { seat: 2 },
        Event::PartnerTurnStarted { seat: 1 },
        Event::TurnEnded { seat: 2 },
        Event::GameWon {
            seat: 1,
            points: 10,
        },
        Event::ResourcesProduced {
            seat: 1,
            resources: one_lumber,
            commodities: CommodityCounts::new([1, 0, 0]),
        },
        Event::ResourceStolen {
            thief: 0,
            victim: 1,
            resource: None,
            commodity: Some(Commodity::Sailcloth),
        },
        Event::TrackRaised {
            seat: 2,
            track: Track::Lamplighters,
            level: 3,
        },
        Event::LandmarkChanged {
            track: Track::Harbour,
            seat: 1,
            corner: Some(CornerId(12)),
        },
        Event::LandmarkChanged {
            track: Track::Foundry,
            seat: 0,
            corner: None,
        },
        Event::EventDieRolled {
            seat: 1,
            face: DieFace::Lamplighters,
        },
        Event::TideRose { gauge: 7 },
        Event::TideArrived {
            strength: 5,
            defence: vec![2, 0, 3],
            held: true,
        },
        Event::KeepersMarkTaken { seat: 2 },
        Event::WatchfiresDarkened,
        Event::CityFlooded {
            seat: 0,
            corner: CornerId(12),
            removed: false,
        },
        Event::WallBuilt {
            seat: 1,
            corner: CornerId(14),
        },
        Event::WallLost {
            seat: 1,
            corner: CornerId(14),
        },
        Event::WatchfireBuilt {
            seat: 2,
            corner: CornerId(20),
        },
        Event::WatchfireRaised {
            seat: 2,
            corner: CornerId(20),
            rank: 2,
        },
        Event::WatchfireLit {
            seat: 2,
            corner: CornerId(20),
        },
        Event::WatchfireMoved {
            seat: 2,
            from: CornerId(20),
            to: CornerId(22),
        },
        Event::WatchfireDisplaced {
            seat: 0,
            from: CornerId(22),
            to: None,
        },
        Event::RobberChased {
            seat: 2,
            corner: CornerId(22),
        },
        Event::PhaseChanged {
            phase: Phase::Flooding {
                owed: vec![0, 2],
                total: 8,
            },
        },
        Event::ProgressCardDrawn {
            seat: 1,
            track: Track::Harbour,
            card: Some(ProgressCard::Pedlar),
        },
        Event::ProgressCardDrawn {
            seat: 2,
            track: Track::Foundry,
            card: None,
        },
        Event::ProgressCardPlayed {
            seat: 1,
            card: ProgressCard::CargoClaim,
        },
        Event::ProgressCardDiscarded {
            seat: 0,
            track: Track::Lamplighters,
            card: None,
        },
        Event::CardsTaken {
            seat: 1,
            from: Some(2),
            resources: ResourceCounts::EMPTY,
            commodities: CommodityCounts::new([0, 1, 0]),
        },
        Event::PedlarMoved {
            seat: 2,
            tile: TileId(4),
            from: Some(1),
        },
        Event::PhaseChanged {
            phase: Phase::DiscardProgress,
        },
        Event::PhaseChanged {
            phase: Phase::ChooseProgressDeck {
                owed: vec![1, 2],
                total: 6,
            },
        },
        Event::PhaseChanged {
            phase: Phase::Displaced {
                seat: 0,
                watchfire: Watchfire {
                    seat: 0,
                    rank: 1,
                    lit: true,
                    ready: false,
                },
                from: CornerId(22),
                resume: Resume::Main,
            },
        },
    ]
}

fn action_samples() -> Vec<Action> {
    let one_brick = ResourceCounts::new([1, 0, 0, 0, 0]);
    let one_lumber = ResourceCounts::new([0, 1, 0, 0, 0]);
    vec![
        Action::PlaceSettlement {
            corner: CornerId(4),
        },
        Action::PlaceRoad { edge: EdgeId(7) },
        Action::RollDice,
        Action::EndTurn,
        Action::BuildRoad { edge: EdgeId(8) },
        Action::BuildSettlement {
            corner: CornerId(5),
        },
        Action::BuildCity {
            corner: CornerId(5),
        },
        Action::BuildShip { edge: EdgeId(140) },
        Action::MoveShip {
            from: EdgeId(140),
            to: EdgeId(9),
        },
        Action::MoveRobber { tile: TileId(3) },
        Action::Steal { victim: 2 },
        Action::MoveCorsair {
            tile: TileId(60),
            victim: Some(1),
        },
        Action::MoveCorsair {
            tile: TileId(61),
            victim: None,
        },
        Action::ChooseLode {
            resources: one_lumber,
        },
        Action::Discard {
            resources: one_brick,
            commodities: CommodityCounts::EMPTY,
        },
        Action::BankTrade {
            give: ResourceCounts::new([6, 0, 0, 0, 0]),
            receive: ResourceCounts::new([0, 0, 0, 1, 1]),
            give_commodities: CommodityCounts::EMPTY,
            receive_commodities: CommodityCounts::EMPTY,
        },
        Action::OfferTrade {
            give: one_brick,
            receive: one_lumber,
            to: Some(1),
            give_commodities: CommodityCounts::EMPTY,
            receive_commodities: CommodityCounts::EMPTY,
        },
        Action::AcceptTrade,
        Action::RejectTrade,
        Action::ConfirmTrade { with: 1 },
        Action::CancelTrade,
        Action::BuyDevelopmentCard,
        Action::PlayKnight,
        Action::PlayRoadBuilding,
        Action::PlayYearOfPlenty {
            first: Resource::Wheat,
            second: Resource::Ore,
        },
        Action::PlayMonopoly {
            resource: Resource::Sheep,
        },
        Action::RaiseTrack {
            track: Track::Foundry,
        },
        Action::PlaceLandmark {
            corner: CornerId(12),
        },
        Action::BuildWall {
            corner: CornerId(12),
        },
        Action::BuildWatchfire {
            corner: CornerId(20),
        },
        Action::RaiseWatchfire {
            corner: CornerId(20),
        },
        Action::LightWatchfire {
            corner: CornerId(20),
        },
        Action::MoveWatchfire {
            from: CornerId(20),
            to: CornerId(22),
        },
        Action::ChaseRobber {
            corner: CornerId(22),
            tile: TileId(4),
        },
        Action::FloodCity {
            corner: CornerId(12),
        },
        Action::PlayProgress {
            card: ProgressCard::Turncoat,
            targets: vec![
                ProgressTarget::Corner {
                    corner: CornerId(20),
                },
                ProgressTarget::Seat { seat: 2 },
                ProgressTarget::Resource {
                    resource: Resource::Ore,
                },
                ProgressTarget::Commodity {
                    commodity: Commodity::Resin,
                },
                ProgressTarget::Track {
                    track: Track::Foundry,
                },
                ProgressTarget::Tile { tile: TileId(4) },
                ProgressTarget::Edge { edge: EdgeId(9) },
                ProgressTarget::Die { value: 6 },
            ],
        },
        Action::PlayProgress {
            card: ProgressCard::Muster,
            targets: Vec::new(),
        },
        Action::DiscardProgress {
            card: ProgressCard::Hoist,
        },
        Action::ChooseProgressDeck {
            track: Track::Lamplighters,
        },
        Action::BankTrade {
            give: ResourceCounts::EMPTY,
            receive: one_brick,
            give_commodities: CommodityCounts::new([0, 2, 0]),
            receive_commodities: CommodityCounts::EMPTY,
        },
    ]
}

/// Every message variant, with game payloads taken from a played game so all events occur.
fn fixtures() -> Value {
    let settings = GameSettings {
        seats: 4,
        points_to_win: 10,
        seed: 11,
        rules: RuleOptions::default(),
        scenario: Scenario::Classic,
        ruleset: Ruleset::Classic,
    };
    let bots = (0..4)
        .map(|seat| {
            let difficulty = if seat % 2 == 0 {
                Difficulty::Random
            } else {
                Difficulty::Heuristic
            };
            create_bot(difficulty, seat)
        })
        .collect();
    let outcome = play_game(settings.clone(), bots, 3000).unwrap();
    let actions: Vec<_> = outcome
        .record
        .entries
        .iter()
        .map(|entry| (entry.seat, entry.action.clone().unwrap()))
        .collect();
    let middle = replay(
        Game::new(settings).unwrap(),
        &outcome.record.entries[..actions.len() / 2],
    )
    .unwrap();
    let seat = middle.pending_seats()[0];
    let owner = user("2b7e151628ae4d2aabf71588ca09cf4f", "Ada");

    let mut client = vec![
        ClientMessage::Authenticate {
            request_id: 1,
            token: "token".to_string(),
        },
        ClientMessage::ListLobbies {
            request_id: 2,
            page: 0,
            per_page: 10,
        },
        ClientMessage::CreateLobby {
            request_id: 3,
            name: "Table".to_string(),
            password: Some("secret".to_string()),
            seats: 4,
            points_to_win: Some(3),
            bot_difficulty: Some(Difficulty::Random),
            away_policy: Some(AwayPolicy::WaitForPlayer),
            turn_seconds: None,
            rules: Some(RuleOptions {
                newcomer_shelter: true,
                even_dice: false,
                harbour_master: true,
            }),
            scenario: Some(Scenario::MistyReach),
            ruleset: None,
        },
        ClientMessage::CreateLobby {
            request_id: 4,
            name: "Open".to_string(),
            password: None,
            seats: 3,
            points_to_win: None,
            bot_difficulty: None,
            away_policy: None,
            turn_seconds: None,
            rules: None,
            scenario: None,
            ruleset: None,
        },
        ClientMessage::JoinLobby {
            request_id: 5,
            lobby: LobbyId(9),
            password: None,
        },
        ClientMessage::LeaveLobby { request_id: 6 },
        ClientMessage::AddBot {
            request_id: 7,
            difficulty: Difficulty::Heuristic,
        },
        ClientMessage::RemoveBot {
            request_id: 8,
            seat: 2,
        },
        ClientMessage::StartGame { request_id: 9 },
        ClientMessage::GetState { request_id: 10 },
        ClientMessage::GetRecord { request_id: 11 },
        ClientMessage::GameReady { request_id: 12 },
    ];
    let sample_actions: Vec<Action> = actions
        .iter()
        .map(|(_, action)| action.clone())
        .chain(action_samples())
        .collect();
    client.extend(sample_actions.iter().map(|action| ClientMessage::Act {
        request_id: 12,
        action: action.clone(),
    }));

    let info = LobbyInfo {
        id: LobbyId(9),
        name: "Table".to_string(),
        owner: owner.clone(),
        has_password: true,
        started: false,
        points_to_win: 3,
        bot_difficulty: Difficulty::Heuristic,
        away_policy: AwayPolicy::BotTakesOver,
        turn_seconds: 0,
        rules: RuleOptions {
            newcomer_shelter: false,
            even_dice: true,
            harbour_master: true,
        },
        scenario: Scenario::ScatteredIsles,
        ruleset: Ruleset::Classic,
    };
    let lobby = LobbyDetails {
        info: info.clone(),
        seats: vec![
            SeatOccupant::Human {
                user: owner.clone(),
            },
            SeatOccupant::Bot {
                difficulty: Difficulty::Random,
                reserved_for: Some(user("3f9c0a525d4e4b8a9e610c7d2a8b1e33", "Bob")),
            },
            SeatOccupant::Bot {
                difficulty: Difficulty::Heuristic,
                reserved_for: None,
            },
            SeatOccupant::Open,
            // One more seat than a game has, so every occupant kind is sampled.
            SeatOccupant::Away {
                user: user("c4a1e8f02b6d4c7e9f135a7b9d0e2c46", "Cy"),
            },
        ],
    };
    let mut server = vec![
        ServerMessage::Welcome {
            request_id: 1,
            user: owner.clone(),
            running_lobby: Some(LobbyId(9)),
        },
        ServerMessage::Lobbies {
            request_id: 2,
            page: 0,
            total: 1,
            lobbies: vec![LobbySummary {
                info,
                seats: 4,
                open_seats: 1,
                bots: 1,
            }],
        },
        ServerMessage::LobbyState {
            request_id: None,
            lobby,
        },
        ServerMessage::LobbyLeft { request_id: 6 },
        ServerMessage::TimeRanOut {
            seat,
            kind: ClockKind::Side,
        },
        ServerMessage::GameStarted {
            request_id: Some(9),
            seat,
            view: middle.view(Some(seat)),
            legal_actions: middle.legal_actions(seat),
            clocks: vec![
                SeatClock {
                    seat,
                    remaining_ms: 41_500,
                    kind: ClockKind::Turn,
                },
                SeatClock {
                    seat: 1,
                    remaining_ms: 900,
                    kind: ClockKind::Side,
                },
            ],
        },
        ServerMessage::Record {
            request_id: 11,
            record: outcome.record.clone(),
        },
    ];
    server.extend(
        error_code_samples()
            .into_iter()
            .map(|code| ServerMessage::Error {
                request_id: Some(12),
                message: code.description(),
                code,
            }),
    );
    server.extend(
        outcome
            .record
            .entries
            .iter()
            .map(|entry| ServerMessage::GameUpdate {
                request_id: None,
                events: entry.events.clone(),
                view: outcome.final_view.clone(),
                legal_actions: Vec::new(),
                clocks: Vec::new(),
            }),
    );
    let event_values: Vec<Value> = event_samples().iter().map(to_json).collect();
    let action_values: Vec<Value> = sample_actions.iter().map(to_json).collect();
    let error_values: Vec<Value> = error_code_samples().iter().map(to_json).collect();
    let client: Vec<Value> = client.iter().map(to_json).collect();
    let server: Vec<Value> = server.iter().map(to_json).collect();
    assert_covers::<ClientMessage>(&client);
    assert_covers::<ServerMessage>(&server);
    assert_covers::<Action>(&action_values);
    assert_covers::<Event>(&event_values);
    assert_covers::<ErrorCode>(&error_values);
    json!({
        "client": client,
        "server": server,
        "actions": action_values,
        "events": event_values,
        "errors": error_values,
    })
}

fn write_fixtures() -> PathBuf {
    let path = Path::new(env!("CARGO_TARGET_TMPDIR")).join("godot-round-trip-fixtures.json");
    fs::write(&path, fixtures().to_string()).unwrap();
    path
}

/// The shapes of `UserId`s: a guest's hyphenated uuid or `kc:` plus a Keycloak subject.
fn is_user_id_shaped(text: &str) -> bool {
    let hyphens_at_uuid_positions = text.len() == 36
        && text.char_indices().all(|(index, character)| match index {
            8 | 13 | 18 | 23 => character == '-',
            _ => character.is_ascii_hexdigit(),
        });
    text.starts_with("kc:") || hyphens_at_uuid_positions
}

/// Every string anywhere in `value`.
fn strings(value: &Value) -> Vec<&str> {
    match value {
        Value::String(text) => vec![text.as_str()],
        Value::Array(items) => items.iter().flat_map(strings).collect(),
        Value::Object(fields) => fields.values().flat_map(strings).collect(),
        _ => Vec::new(),
    }
}

#[test]
fn server_messages_name_users_only_by_public_id() {
    let fixtures = fixtures();
    let leaked: Vec<&str> = strings(&fixtures["server"])
        .into_iter()
        .filter(|text| is_user_id_shaped(text))
        .collect();
    assert!(leaked.is_empty(), "user ids in server messages: {leaked:?}");
}

#[test]
fn generated_classes_round_trip_every_message() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let fixtures_path = write_fixtures();

    run_script(
        &godot,
        Project::Api,
        "round_trip.gd",
        fixtures_path.to_str().unwrap(),
        "ROUND_TRIP_OK",
    );
}

/// A server with instant bots on an ephemeral port, running on `runtime` until the test ends; `seed`
/// fixes the board, dice and bots of every game.
/// Two workers per test server: one runtime per test with a thread per core exhausts the virtual memory ceiling of
/// `tools/run_limited.sh` once the tests run in parallel.
fn test_runtime() -> tokio::runtime::Runtime {
    tokio::runtime::Builder::new_multi_thread()
        .worker_threads(2)
        .enable_all()
        .build()
        .unwrap()
}

fn start_server(runtime: &tokio::runtime::Runtime, seed: Option<u64>) -> String {
    let config = Config {
        bot_delay: Duration::ZERO,
        // Scripted clients answer every update at once; the limiter has its own server tests.
        messages_per_second: 10_000,
        seed,
        ..Config::new(Some(
            SessionSecret::new((0..32).collect::<Vec<u8>>()).unwrap(),
        ))
    };
    start_server_with(runtime, config)
}

fn start_server_with(runtime: &tokio::runtime::Runtime, config: Config) -> String {
    let address = runtime.block_on(async {
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let address = listener.local_addr().unwrap();
        tokio::spawn(serve(
            listener,
            config,
            MemoryStore::default(),
            MemoryIdentityStore::default(),
            std::future::pending(),
        ));
        address
    });
    format!("http://{address}")
}

#[test]
fn generated_client_plays_against_a_real_server() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let runtime = test_runtime();
    let server = start_server(&runtime, None);

    run_script(&godot, Project::Api, "live_game.gd", &server, "LIVE_OK");
}

#[test]
fn game_client_plays_a_full_game_and_rejoins_it() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let runtime = test_runtime();
    let server = start_server(&runtime, None);

    run_script(
        &godot,
        Project::Game,
        "full_game.gd",
        &server,
        "FULL_GAME_OK",
    );
}

#[test]
fn main_scene_plays_a_full_game_with_mouse_clicks_only() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let runtime = test_runtime();
    let server = start_server(&runtime, Some(4));

    run_script(&godot, Project::Game, "ui_game.gd", &server, "UI_GAME_OK");
}

/// With this server seed the four-seat tide game of the mouse player sees a held and a breached arrival (turn 81).
const TIDE_SEED: u64 = 10;
const TIDE_TURNS: u32 = 40;

fn play_mouse_game_with_seats(seats: u8) {
    let Some(godot) = godot_binary() else {
        return;
    };
    let runtime = test_runtime();
    let server = start_server(&runtime, Some(4));

    run_script_with(
        &godot,
        Project::Game,
        "ui_game.gd",
        &[&server, &format!("seats={seats}")],
        "UI_GAME_OK",
    );
}

#[test]
fn main_scene_plays_a_five_seat_game_with_mouse_clicks_only() {
    play_mouse_game_with_seats(5);
}

#[test]
fn main_scene_plays_a_six_seat_game_with_mouse_clicks_only() {
    play_mouse_game_with_seats(6);
}

/// A store two servers in a row share, so the second one restores the games of the first.
#[derive(Clone, Default)]
struct SharedStore(Arc<MemoryStore>);

impl GameStore for SharedStore {
    async fn create_game(&self, game: NewGame) -> Result<GameId, StoreError> {
        self.0.create_game(game).await
    }

    async fn append_action(
        &self,
        game: GameId,
        action: settler_island_game::RecordEntry,
        snapshot: Option<Game>,
    ) -> Result<(), StoreError> {
        self.0.append_action(game, action, snapshot).await
    }

    async fn load_running(&self) -> Result<Vec<StoredGame>, StoreError> {
        self.0.load_running().await
    }

    async fn finish(&self, game: GameId, winner: u8) -> Result<(), StoreError> {
        self.0.finish(game, winner).await
    }

    async fn abandon(&self, game: GameId) -> Result<(), StoreError> {
        self.0.abandon(game).await
    }

    async fn set_attended(&self, game: GameId, attended: bool) -> Result<(), StoreError> {
        self.0.set_attended(game, attended).await
    }
}

fn start_server_on(
    runtime: &tokio::runtime::Runtime,
    port: u16,
    store: SharedStore,
    scenarios_enabled: bool,
    tide_mode_enabled: bool,
    seed: u64,
) -> std::net::SocketAddr {
    let config = Config {
        // Zero-delay bots finish a whole round of setup moves while the client still builds its table; the
        // queued state answers pass the outbox budget (256 KB) and the server drops the slow client.
        bot_delay: Duration::from_millis(20),
        messages_per_second: 10_000,
        seed: Some(seed),
        scenarios_enabled,
        tide_mode_enabled,
        ..Config::new(Some(
            SessionSecret::new((0..32).collect::<Vec<u8>>()).unwrap(),
        ))
    };
    runtime.block_on(async {
        let listener = tokio::net::TcpListener::bind(("127.0.0.1", port))
            .await
            .unwrap();
        let address = listener.local_addr().unwrap();
        tokio::spawn(serve(
            listener,
            config,
            store,
            MemoryIdentityStore::default(),
            std::future::pending(),
        ));
        address
    })
}

/// The mouse player reaches its own build turn in a six-seat game, the server is dropped and started again on the
/// same port, and the client connects again, lands in the same build turn with a fresh clock and plays on to the end.
#[test]
fn main_scene_rejoins_its_build_turn_after_a_server_restart() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let store = SharedStore::default();
    let first = test_runtime();
    let address = start_server_on(&first, 0, store.clone(), false, false, 4);
    let directory = fresh_root("restart-build-turn");
    let argument = format!("restart={}", directory.display());
    let server = format!("http://{address}");
    let marker = directory.join("build_turn");
    let watcher = std::thread::spawn(move || {
        let started = Instant::now();
        while !marker.exists() {
            assert!(started.elapsed() < GODOT_TIMEOUT, "no build turn reached");
            std::thread::sleep(Duration::from_millis(50));
        }
        // Deliberate wait: the clock's run before the restart must not carry over.
        std::thread::sleep(Duration::from_secs(3));
        drop(first);
        let second = test_runtime();
        start_server_on(&second, address.port(), store, false, false, 4);
        fs::write(directory.join("restarted"), "").unwrap();
        second
    });

    run_script_with(
        &godot,
        Project::Game,
        "ui_game.gd",
        &[&server, "seats=6", &argument],
        "UI_GAME_OK",
    );
    drop(watcher.join().unwrap());
}

/// One human and two bots on a scenario map, played through the mouse: the human builds and moves a ship and takes the
/// corsair when it is offered. The game stops at `turns` (a full game on a map takes too long for the gate).
fn play_mouse_map(map: &str, turns: u32) {
    let Some(godot) = godot_binary() else {
        return;
    };
    let store = SharedStore::default();
    let runtime = test_runtime();
    let address = start_server_on(&runtime, 0, store, true, false, 3);
    let server = format!("http://{address}");

    run_script_with(
        &godot,
        Project::Game,
        "ui_game.gd",
        &[
            &server,
            "seats=3",
            &format!("map={map}"),
            &format!("turns={turns}"),
        ],
        "UI_GAME_OK",
    );
}

#[test]
fn main_scene_plays_outer_reefs_with_ships_and_the_corsair_through_the_mouse() {
    play_mouse_map("OuterReefs", 40);
}

#[test]
fn main_scene_plays_misty_reach_with_ships_through_the_mouse() {
    play_mouse_map("MistyReach", 40);
}

#[test]
fn main_scene_plays_scattered_isles_with_ships_and_the_corsair_through_the_mouse() {
    play_mouse_map("ScatteredIsles", 40);
}

/// A scenario game with a ship is stopped on the human's own main phase, the server restarts on the same port and the
/// rejoined game has the same turn and the same ships.
#[test]
fn main_scene_rejoins_a_scenario_game_after_a_server_restart() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let store = SharedStore::default();
    let first = test_runtime();
    let address = start_server_on(&first, 0, store.clone(), true, false, 3);
    let directory = fresh_root("restart-scenario");
    let argument = format!("restart={}", directory.display());
    let server = format!("http://{address}");
    let marker = directory.join("build_turn");
    let watcher = std::thread::spawn(move || {
        let started = Instant::now();
        while !marker.exists() {
            assert!(started.elapsed() < GODOT_TIMEOUT, "no ship built");
            std::thread::sleep(Duration::from_millis(50));
        }
        drop(first);
        let second = test_runtime();
        start_server_on(&second, address.port(), store, true, false, 3);
        fs::write(directory.join("restarted"), "").unwrap();
        second
    });

    run_script_with(
        &godot,
        Project::Game,
        "ui_game.gd",
        &[&server, "seats=3", "map=MistyReach", "turns=30", &argument],
        "UI_GAME_OK",
    );
    drop(watcher.join().unwrap());
}

/// One human and `seats - 1` bots in the Tide and Watchfires mode, played through the mouse. With four seats the human
/// raises a track, builds and lights a watchfire and plays a progress card with a target, and a held and a breached
/// arrival happen; the game stops at turn `turns`.
fn play_mouse_tide(seats: u8, turns: u32, seed: u64) {
    let Some(godot) = godot_binary() else {
        return;
    };
    let runtime = test_runtime();
    let address = start_server_on(&runtime, 0, SharedStore::default(), false, true, seed);
    let server = format!("http://{address}");

    run_script_with(
        &godot,
        Project::Game,
        "ui_game.gd",
        &[
            &server,
            "tide",
            &format!("seats={seats}"),
            &format!("turns={turns}"),
        ],
        "UI_GAME_OK",
    );
}

#[test]
fn main_scene_plays_a_four_seat_tide_game_through_the_mouse() {
    play_mouse_tide(4, TIDE_TURNS, TIDE_SEED);
}

#[test]
fn main_scene_plays_a_six_seat_tide_game_to_a_turn_cap() {
    play_mouse_tide(6, 40, TIDE_SEED);
}

/// The human stops on its first forced choice of a tide game (flooding or another), the server restarts on the same port
/// and the rejoined table offers the same choice.
#[test]
fn main_scene_rejoins_a_tide_game_after_a_restart_in_a_forced_choice() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let store = SharedStore::default();
    let first = test_runtime();
    let address = start_server_on(&first, 0, store.clone(), false, true, TIDE_SEED);
    let directory = fresh_root("restart-tide");
    let argument = format!("restart={}", directory.display());
    let server = format!("http://{address}");
    let marker = directory.join("build_turn");
    let watcher = std::thread::spawn(move || {
        let started = Instant::now();
        while !marker.exists() {
            assert!(
                started.elapsed() < GODOT_TIMEOUT,
                "no forced choice reached"
            );
            std::thread::sleep(Duration::from_millis(50));
        }
        drop(first);
        let second = test_runtime();
        start_server_on(&second, address.port(), store, false, true, TIDE_SEED);
        fs::write(directory.join("restarted"), "").unwrap();
        second
    });

    run_script_with(
        &godot,
        Project::Game,
        "ui_game.gd",
        &[&server, "tide", "seats=4", "turns=30", &argument],
        "UI_GAME_OK",
    );
    drop(watcher.join().unwrap());
}

#[test]
fn main_scene_plays_a_full_game_while_the_window_is_resized() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let runtime = test_runtime();
    let server = start_server(&runtime, Some(4));

    run_script_with(
        &godot,
        Project::Game,
        "ui_game.gd",
        &[&server, "resize"],
        "UI_GAME_OK",
    );
}

/// `GameStarted` for `seat` at the current state of `game`.
fn game_started(game: &Game, seat: u8) -> Value {
    to_json(&ServerMessage::GameStarted {
        request_id: None,
        seat,
        view: game.view(Some(seat)),
        legal_actions: game.legal_actions(seat),
        clocks: Vec::new(),
    })
}

/// Two generic ports one free edge apart: four generic corners in a row along the coast.
fn has_adjacent_generic_ports(game: &Game) -> bool {
    let board = game.board();
    let is_generic = |corner| board.corner(corner).unwrap().port == Some(Port::Generic);
    let generic_edges = board
        .edges()
        .iter()
        .filter(|edge| edge.corners.iter().all(|corner| is_generic(*corner)))
        .count();
    generic_edges > 4
}

/// Fresh five- and six-seat games on the large island, as the seat that acts first sees them.
fn large_board_fixtures() -> Value {
    let started = |seats: u8| {
        let game = Game::new(GameSettings {
            seats,
            points_to_win: 10,
            seed: 23,
            rules: RuleOptions::default(),
            scenario: Scenario::Classic,
            ruleset: Ruleset::Classic,
        })
        .unwrap();
        game_started(&game, game.pending_seats()[0])
    };
    json!({"five": started(5), "six": started(6)})
}

/// A fresh game in its setup phase on a board with adjacent generic ports, and a late bot game where
/// the robber is about to move, so the board shows roads, settlements, cities and robber targets.
fn board_fixtures() -> Value {
    let settings = GameSettings {
        seats: 4,
        points_to_win: 10,
        seed: 23,
        rules: RuleOptions::default(),
        scenario: Scenario::Classic,
        ruleset: Ruleset::Classic,
    };
    let setup = (0..)
        .map(|seed| {
            Game::new(GameSettings {
                seed,
                rules: RuleOptions::default(),
                ..settings.clone()
            })
            .unwrap()
        })
        .find(has_adjacent_generic_ports)
        .unwrap();
    let bots = (0..4)
        .map(|seat| create_bot(Difficulty::Heuristic, seat))
        .collect();
    let outcome = play_game(settings.clone(), bots, 3000).unwrap();
    let actions: Vec<_> = outcome
        .record
        .entries
        .iter()
        .map(|entry| (entry.seat, entry.action.clone().unwrap()))
        .collect();
    let last_robber_move = actions
        .iter()
        .rposition(|(_, action)| matches!(action, Action::MoveRobber { .. }))
        .unwrap();
    let middle = replay(
        Game::new(settings).unwrap(),
        &outcome.record.entries[..last_robber_move],
    )
    .unwrap();
    json!({
        "setup": game_started(&setup, setup.pending_seats()[0]),
        "middle": game_started(&middle, actions[last_robber_move].0),
    })
}

/// The first state of a heuristic bot game on `scenario` where some seat may take an action that `wanted` accepts,
/// as that seat sees it; `None` when the game never offers one.
fn first_state_offering(
    scenario: Scenario,
    seed: u64,
    wanted: impl Fn(&Action) -> bool,
) -> Option<Value> {
    let settings = GameSettings {
        seats: 4,
        points_to_win: scenario.points_to_win(),
        seed,
        rules: RuleOptions::default(),
        scenario,
        ruleset: Ruleset::Classic,
    };
    let bots = (0..4)
        .map(|seat| create_bot(Difficulty::Heuristic, seat))
        .collect();
    let outcome = play_game(settings.clone(), bots, 4000).unwrap();
    let mut game = Game::new(settings).unwrap();
    for entry in &outcome.record.entries {
        for seat in game.pending_seats() {
            if game.legal_actions(seat).iter().any(&wanted) {
                return Some(game_started(&game, seat));
            }
        }
        game.apply(entry.seat, entry.action.clone().unwrap())
            .unwrap();
    }
    None
}

/// A state of a scenario game half way through, as the seat on the move sees it: ships, landfalls and charted tiles
/// on the board.
fn scenario_middle(scenario: Scenario, seed: u64) -> Value {
    let settings = GameSettings {
        seats: 4,
        points_to_win: scenario.points_to_win(),
        seed,
        rules: RuleOptions::default(),
        scenario,
        ruleset: Ruleset::Classic,
    };
    let bots = (0..4)
        .map(|seat| create_bot(Difficulty::Heuristic, seat))
        .collect();
    let outcome = play_game(settings.clone(), bots, 4000).unwrap();
    let entries = &outcome.record.entries;
    let middle = replay(
        Game::new(settings).unwrap(),
        &entries[..entries.len() * 2 / 3],
    )
    .unwrap();
    game_started(&middle, middle.pending_seats()[0])
}

/// Per scenario: the board half way through a bot game, and the first states where a seat may build a ship, move a
/// ship and (on maps with the corsair) move the corsair; plus a fresh classic game that must look as it always did.
fn scenario_fixtures() -> Value {
    let mut maps = serde_json::Map::new();
    for (name, scenario) in [
        ("outer_reefs", Scenario::OuterReefs),
        ("misty_reach", Scenario::MistyReach),
        ("scattered_isles", Scenario::ScatteredIsles),
    ] {
        let fixture = json!({
            "middle": scenario_middle(scenario, 5),
            "build_ship": first_state_offering(scenario, 5, |action| matches!(action, Action::BuildShip { .. })),
            "move_ship": first_state_offering(scenario, 5, |action| matches!(action, Action::MoveShip { .. })),
            "corsair": first_state_offering(scenario, 5, |action| matches!(action, Action::MoveCorsair { .. })),
        });
        maps.insert(name.to_string(), fixture);
    }
    let classic = Game::new(GameSettings {
        seats: 4,
        points_to_win: 10,
        seed: 23,
        rules: RuleOptions::default(),
        scenario: Scenario::Classic,
        ruleset: Ruleset::Classic,
    })
    .unwrap();
    json!({"maps": maps, "classic": game_started(&classic, classic.pending_seats()[0])})
}

#[test]
fn scenario_boards_draw_sea_ships_and_corsair_and_pick_ship_and_corsair_moves() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let fixtures_path = Path::new(env!("CARGO_TARGET_TMPDIR")).join("godot-scenario-fixtures.json");
    fs::write(&fixtures_path, scenario_fixtures().to_string()).unwrap();

    run_script(
        &godot,
        Project::Game,
        "scenario_board_test.gd",
        fixtures_path.to_str().unwrap(),
        "SCENARIO_BOARD_OK",
    );
}

#[test]
fn board_geometry_places_shared_corners_once_and_ports_apart() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let fixtures_path = Path::new(env!("CARGO_TARGET_TMPDIR")).join("godot-board-fixtures.json");
    fs::write(&fixtures_path, board_fixtures().to_string()).unwrap();

    run_script(
        &godot,
        Project::Game,
        "board_geometry_test.gd",
        fixtures_path.to_str().unwrap(),
        "BOARD_GEOMETRY_OK",
    );
}

#[test]
fn board3d_picks_every_target_type_frames_the_island_and_syncs_once() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let fixtures_path = Path::new(env!("CARGO_TARGET_TMPDIR")).join("godot-board3d-fixtures.json");
    fs::write(&fixtures_path, board_fixtures().to_string()).unwrap();

    run_script(
        &godot,
        Project::Game,
        "board3d_test.gd",
        fixtures_path.to_str().unwrap(),
        "BOARD3D_OK",
    );
}

#[test]
fn ore_mountains_never_hide_a_piece_from_the_game_camera() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let fixtures_path = Path::new(env!("CARGO_TARGET_TMPDIR")).join("godot-ore-fixtures.json");
    fs::write(&fixtures_path, board_fixtures().to_string()).unwrap();

    run_script(
        &godot,
        Project::Game,
        "ore_occlusion_test.gd",
        fixtures_path.to_str().unwrap(),
        "ORE_OCCLUSION_OK",
    );
}

#[test]
fn flat_ore_tiles_never_hide_a_piece_at_any_camera_pitch() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let fixtures_path = Path::new(env!("CARGO_TARGET_TMPDIR")).join("godot-ore-flat-fixtures.json");
    fs::write(&fixtures_path, board_fixtures().to_string()).unwrap();

    run_script_with(
        &godot,
        Project::Game,
        "ore_occlusion_test.gd",
        &[fixtures_path.to_str().unwrap(), "flat"],
        "ORE_OCCLUSION_OK",
    );
}

/// Known limitation: at the lowest camera pitch the plateau and the mine shelf still rise over the middle of a road
/// on the far side; only the tops of pieces stay visible there.
#[test]
#[ignore = "known limitation: roads and house centres behind an ore mountain at the lowest camera pitch"]
fn ore_mountains_never_hide_a_piece_centre_at_the_lowest_camera_pitch() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let fixtures_path =
        Path::new(env!("CARGO_TARGET_TMPDIR")).join("godot-ore-strict-fixtures.json");
    fs::write(&fixtures_path, board_fixtures().to_string()).unwrap();

    run_script_with(
        &godot,
        Project::Game,
        "ore_occlusion_test.gd",
        &[fixtures_path.to_str().unwrap(), "strict"],
        "ORE_OCCLUSION_OK",
    );
}

#[test]
fn seat_stations_show_every_opponent_hand_and_supply_at_the_anchors_the_motion_flies_to() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let fixtures_path = Path::new(env!("CARGO_TARGET_TMPDIR")).join("godot-seats-fixtures.json");
    fs::write(&fixtures_path, board_fixtures().to_string()).unwrap();

    run_script(
        &godot,
        Project::Game,
        "seat_stations_test.gd",
        fixtures_path.to_str().unwrap(),
        "SEATS_OK",
    );
}

#[test]
fn large_table_keeps_five_and_six_stations_apart_and_in_view() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let fixtures_path = Path::new(env!("CARGO_TARGET_TMPDIR")).join("godot-large-fixtures.json");
    fs::write(&fixtures_path, large_board_fixtures().to_string()).unwrap();

    run_script(
        &godot,
        Project::Game,
        "large_table_test.gd",
        fixtures_path.to_str().unwrap(),
        "LARGE_TABLE_OK",
    );
}

#[test]
fn table_menus_leave_no_widget_over_the_board_and_keep_every_label_readable_at_1280x720() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let fixtures_path = Path::new(env!("CARGO_TARGET_TMPDIR")).join("godot-menus-fixtures.json");
    fs::write(&fixtures_path, board_fixtures().to_string()).unwrap();

    run_script(
        &godot,
        Project::Game,
        "table_menus_test.gd",
        fixtures_path.to_str().unwrap(),
        "MENUS_OK",
    );
}

#[test]
fn lobby_table_rows_expand_one_at_a_time_join_and_open_the_create_form() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let root = project_root(&godot, Project::Game);
    let home = root.join("homes").join("lobby_browser_test.gd");
    let output = run_godot(&godot, root, &home, &["-s", "lobby_browser_test.gd"]);
    assert!(output.contains("LOBBY_BROWSER_OK"), "{output}");
}

#[test]
fn rule_option_switches_send_the_choice_and_the_lobby_room_names_the_active_options() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let root = project_root(&godot, Project::Game);
    let home = root.join("homes").join("rule_options_test.gd");
    let output = run_godot(&godot, root, &home, &["-s", "rule_options_test.gd"]);
    assert!(output.contains("RULE_OPTIONS_OK"), "{output}");
}

#[test]
fn game_choice_form_sends_one_pair_per_entry_and_shows_the_refusal_inline() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let root = project_root(&godot, Project::Game);
    let home = root.join("homes").join("tide_lobby_test.gd");
    let output = run_godot(&godot, root, &home, &["-s", "tide_lobby_test.gd"]);
    assert!(output.contains("TIDE_LOBBY_OK"), "{output}");
}

#[test]
fn tide_hud_panels_send_their_actions_and_show_only_the_own_hidden_cards() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let fixtures_path = Path::new(env!("CARGO_TARGET_TMPDIR")).join("godot-tide-hud-fixtures.json");
    fs::write(&fixtures_path, board_fixtures().to_string()).unwrap();

    run_script(
        &godot,
        Project::Game,
        "tide_hud_test.gd",
        fixtures_path.to_str().unwrap(),
        "TIDE_HUD_OK",
    );
}

#[test]
fn player_status_cards_show_every_seat_of_the_view_with_the_own_card_first() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let fixtures_path =
        Path::new(env!("CARGO_TARGET_TMPDIR")).join("godot-status-cards-fixtures.json");
    fs::write(&fixtures_path, board_fixtures().to_string()).unwrap();

    run_script(
        &godot,
        Project::Game,
        "status_cards_test.gd",
        fixtures_path.to_str().unwrap(),
        "STATUS_CARDS_OK",
    );
}

#[test]
fn table_status_bar_says_the_prompt_and_shows_messages_for_a_seven_and_an_award_that_fade_away() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let fixtures_path =
        Path::new(env!("CARGO_TARGET_TMPDIR")).join("godot-status-bar-fixtures.json");
    fs::write(&fixtures_path, board_fixtures().to_string()).unwrap();

    run_script(
        &godot,
        Project::Game,
        "table_status_bar_test.gd",
        fixtures_path.to_str().unwrap(),
        "STATUS_BAR_OK",
    );
}

#[test]
fn table_corner_buttons_open_settings_and_history_clear_of_the_board() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let fixtures_path =
        Path::new(env!("CARGO_TARGET_TMPDIR")).join("godot-table-corner-fixtures.json");
    fs::write(&fixtures_path, board_fixtures().to_string()).unwrap();
    run_script(
        &godot,
        Project::Game,
        "table_corner_test.gd",
        fixtures_path.to_str().unwrap(),
        "CORNER_OK",
    );
}

/// The camera pans freely with the mouse, and the Roll dice / End turn button is docked to the projected dice tray,
/// so a panned table carries the button out of the window and the turn can only go on with a key or a camera reset.
#[test]
fn turn_button_stays_inside_the_window_when_the_camera_is_panned() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let fixtures_path =
        Path::new(env!("CARGO_TARGET_TMPDIR")).join("godot-camera-turn-button-fixtures.json");
    fs::write(&fixtures_path, board_fixtures().to_string()).unwrap();
    run_script(
        &godot,
        Project::Game,
        "camera_turn_button_bug.gd",
        fixtures_path.to_str().unwrap(),
        "CAMERA_BUTTON_OK",
    );
}

#[test]
fn table_own_side_shows_the_supply_the_hand_and_takes_a_discard() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let fixtures_path =
        Path::new(env!("CARGO_TARGET_TMPDIR")).join("godot-table-own-side-fixtures.json");
    fs::write(&fixtures_path, board_fixtures().to_string()).unwrap();
    run_script(
        &godot,
        Project::Game,
        "table_own_side_test.gd",
        fixtures_path.to_str().unwrap(),
        "TABLE_OWN_SIDE_OK",
    );
}

#[test]
fn table_trade_panel_counts_what_is_held_trades_with_the_bank_and_pushes_down() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let fixtures_path =
        Path::new(env!("CARGO_TARGET_TMPDIR")).join("godot-table-trade-panel-fixtures.json");
    fs::write(&fixtures_path, board_fixtures().to_string()).unwrap();
    run_script(
        &godot,
        Project::Game,
        "table_trade_panel_test.gd",
        fixtures_path.to_str().unwrap(),
        "TABLE_TRADE_PANEL_OK",
    );
}

#[test]
fn own_time_ran_out_drops_half_done_ui_state_in_either_message_order() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let fixtures_path =
        Path::new(env!("CARGO_TARGET_TMPDIR")).join("godot-own-time-ran-out-fixtures.json");
    fs::write(&fixtures_path, board_fixtures().to_string()).unwrap();
    run_script(
        &godot,
        Project::Game,
        "own_time_ran_out_test.gd",
        fixtures_path.to_str().unwrap(),
        "OWN_TIME_RAN_OUT_OK",
    );
}

#[test]
fn table_trade_answers_show_on_the_board_and_auto_decline_refuses_once() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let fixtures_path =
        Path::new(env!("CARGO_TARGET_TMPDIR")).join("godot-table-trade-answers-fixtures.json");
    fs::write(&fixtures_path, board_fixtures().to_string()).unwrap();
    run_script(
        &godot,
        Project::Game,
        "table_trade_answers_test.gd",
        fixtures_path.to_str().unwrap(),
        "TABLE_TRADE_ANSWERS_OK",
    );
}

#[test]
fn table_cards_sway_and_lift_only_while_animations_run() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let fixtures_path =
        Path::new(env!("CARGO_TARGET_TMPDIR")).join("godot-card-life-fixtures.json");
    fs::write(&fixtures_path, board_fixtures().to_string()).unwrap();
    run_script(
        &godot,
        Project::Game,
        "card_life_test.gd",
        fixtures_path.to_str().unwrap(),
        "CARD_LIFE_OK",
    );
}

#[test]
fn board3d_motion_lands_dice_on_the_server_faces_and_leaves_nothing_in_flight() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let fixtures_path = Path::new(env!("CARGO_TARGET_TMPDIR")).join("godot-motion-fixtures.json");
    fs::write(&fixtures_path, board_fixtures().to_string()).unwrap();

    run_script(
        &godot,
        Project::Game,
        "motion_test.gd",
        fixtures_path.to_str().unwrap(),
        "MOTION_OK",
    );
}

#[test]
fn board3d_deal_starts_in_a_fresh_setup_only_blocks_input_and_ends_in_place() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let fixtures_path = Path::new(env!("CARGO_TARGET_TMPDIR")).join("godot-deal-fixtures.json");
    fs::write(&fixtures_path, board_fixtures().to_string()).unwrap();

    run_script(
        &godot,
        Project::Game,
        "deal_test.gd",
        fixtures_path.to_str().unwrap(),
        "DEAL_OK",
    );
}

#[test]
fn board3d_flights_land_on_the_stack_they_change_and_counts_wait_for_them() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let fixtures_path = Path::new(env!("CARGO_TARGET_TMPDIR")).join("godot-targets-fixtures.json");
    fs::write(&fixtures_path, board_fixtures().to_string()).unwrap();

    run_script(
        &godot,
        Project::Game,
        "motion_targets_test.gd",
        fixtures_path.to_str().unwrap(),
        "TARGETS_OK",
    );
}

/// The motion cut from milestone 3 (stand shakes on a steal, road glow on an award): fails until it is built.
#[test]
#[ignore = "3D motion cuts not built: victim stand shake, longest road glow"]
fn board3d_motion_cuts_show_their_symptom() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let fixtures_path =
        Path::new(env!("CARGO_TARGET_TMPDIR")).join("godot-motion-cuts-fixtures.json");
    fs::write(&fixtures_path, board_fixtures().to_string()).unwrap();

    run_script(
        &godot,
        Project::Game,
        "motion_cuts_test.gd",
        fixtures_path.to_str().unwrap(),
        "CUTS_OK",
    );
}

#[test]
fn hud_steal_list_sends_the_steal_of_the_clicked_victim() {
    let Some(godot) = godot_binary() else {
        return;
    };

    run_script(
        &godot,
        Project::Game,
        "hud_steal_list_test.gd",
        "",
        "HUD_STEAL_LIST_OK",
    );
}

#[test]
fn hud_ship_buttons_lode_panel_corsair_prompt_and_route_award_follow_the_legal_actions() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let fixtures_path =
        Path::new(env!("CARGO_TARGET_TMPDIR")).join("godot-hud-ships-fixtures.json");
    fs::write(&fixtures_path, board_fixtures().to_string()).unwrap();

    run_script(
        &godot,
        Project::Game,
        "hud_ships_test.gd",
        fixtures_path.to_str().unwrap(),
        "HUD_SHIPS_OK",
    );
}

#[test]
fn hud_robs_the_only_victim_at_once_and_asks_when_there_are_several() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let fixtures_path =
        Path::new(env!("CARGO_TARGET_TMPDIR")).join("godot-auto-steal-fixtures.json");
    fs::write(&fixtures_path, board_fixtures().to_string()).unwrap();

    run_script(
        &godot,
        Project::Game,
        "hud_auto_steal_test.gd",
        fixtures_path.to_str().unwrap(),
        "HUD_AUTO_STEAL_OK",
    );
}

#[test]
fn ui_frame_shows_title_note_header_button_and_body() {
    let Some(godot) = godot_binary() else {
        return;
    };

    run_script(&godot, Project::Game, "ui_frame_test.gd", "", "UI_FRAME_OK");
}

#[test]
fn hud_spacing_foundation_sets_card_padding_band_height_and_control_minimums() {
    let Some(godot) = godot_binary() else {
        return;
    };

    run_script(
        &godot,
        Project::Game,
        "hud_spacing_test.gd",
        "",
        "HUD_SPACING_OK",
    );
}

#[test]
fn every_interactive_control_is_one_plate_family_forty_high() {
    let Some(godot) = godot_binary() else {
        return;
    };

    run_script(
        &godot,
        Project::Game,
        "control_family_test.gd",
        "",
        "CONTROL_FAMILY_OK",
    );
}

#[test]
fn lobby_screens_follow_the_spacing_scale() {
    let Some(godot) = godot_binary() else {
        return;
    };

    run_script(
        &godot,
        Project::Game,
        "lobby_spacing_test.gd",
        "",
        "LOBBY_SPACING_OK",
    );
}

#[test]
fn notice_and_corner_popups_share_the_hud_spacing() {
    let Some(godot) = godot_binary() else {
        return;
    };

    run_script(
        &godot,
        Project::Game,
        "hud_popups_test.gd",
        "",
        "HUD_POPUPS_OK",
    );
}

#[test]
fn lobby_backdrop_shows_the_board_of_every_game_choice_and_of_the_lobby() {
    let Some(godot) = godot_binary() else {
        return;
    };

    run_script(
        &godot,
        Project::Game,
        "lobby_backdrop_test.gd",
        "",
        "LOBBY_BACKDROP_OK",
    );
}

#[test]
fn dragging_the_empty_backdrop_turns_the_island_and_menu_controls_do_not() {
    let Some(godot) = godot_binary() else {
        return;
    };

    run_script(
        &godot,
        Project::Game,
        "backdrop_drag_test.gd",
        "",
        "BACKDROP_DRAG_OK",
    );
}

#[test]
fn robber_pedlar_and_ships_stand_clear_of_terrain_props_and_shore() {
    let Some(godot) = godot_binary() else {
        return;
    };

    run_script(
        &godot,
        Project::Game,
        "board_pieces_test.gd",
        "",
        "BOARD_PIECES_OK",
    );
}

#[test]
fn backdrop_boards_stay_in_the_free_area_at_every_island_angle() {
    let Some(godot) = godot_binary() else {
        return;
    };

    run_script(
        &godot,
        Project::Game,
        "backdrop_fit_test.gd",
        "",
        "BACKDROP_FIT_OK",
    );
}

#[test]
fn welcome_backdrop_follows_the_window_pixels_and_leaving_asks_first() {
    let Some(godot) = godot_binary() else {
        return;
    };

    run_script(
        &godot,
        Project::Game,
        "welcome_backdrop_test.gd",
        "",
        "BACKDROP_OK",
    );
}

#[test]
fn dice_stats_sum_the_seats_and_scale_the_expected_markers_with_the_rolls() {
    let Some(godot) = godot_binary() else {
        return;
    };

    run_script(
        &godot,
        Project::Game,
        "dice_stats_test.gd",
        "",
        "DICE_STATS_OK",
    );
}

#[test]
fn game_state_offers_a_rate_limited_act_again() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let game = Game::new(GameSettings {
        seats: 4,
        points_to_win: 10,
        seed: 5,
        rules: RuleOptions::default(),
        scenario: Scenario::Classic,
        ruleset: Ruleset::Classic,
    })
    .unwrap();
    let fixture_path = Path::new(env!("CARGO_TARGET_TMPDIR")).join("godot-game-state.json");
    let mut fixture = game_started(&game, 0);
    fixture["rate_limited"] = to_json(&ServerMessage::Error {
        request_id: None,
        message: ErrorCode::RateLimited.description(),
        code: ErrorCode::RateLimited,
    });
    fs::write(&fixture_path, fixture.to_string()).unwrap();

    run_script(
        &godot,
        Project::Game,
        "game_state_test.gd",
        fixture_path.to_str().unwrap(),
        "GAME_STATE_OK",
    );
}

#[test]
fn turn_clocks_count_down_locally_and_end_when_the_human_leaves_the_seat() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let game = Game::new(GameSettings {
        seats: 4,
        points_to_win: 10,
        seed: 5,
        rules: RuleOptions::default(),
        scenario: Scenario::Classic,
        ruleset: Ruleset::Classic,
    })
    .unwrap();
    let fixture_path = Path::new(env!("CARGO_TARGET_TMPDIR")).join("godot-turn-clocks.json");
    fs::write(&fixture_path, game_started(&game, 0).to_string()).unwrap();

    run_script(
        &godot,
        Project::Game,
        "turn_clocks_test.gd",
        fixture_path.to_str().unwrap(),
        "TURN_CLOCKS_OK",
    );
}

#[test]
fn event_player_shows_a_view_only_after_its_events() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let game = Game::new(GameSettings {
        seats: 4,
        points_to_win: 10,
        seed: 5,
        rules: RuleOptions::default(),
        scenario: Scenario::Classic,
        ruleset: Ruleset::Classic,
    })
    .unwrap();
    let fixture_path = Path::new(env!("CARGO_TARGET_TMPDIR")).join("godot-event-player.json");
    fs::write(&fixture_path, game_started(&game, 0).to_string()).unwrap();

    run_script(
        &godot,
        Project::Game,
        "event_player_test.gd",
        fixture_path.to_str().unwrap(),
        "EVENT_PLAYER_OK",
    );
}

#[test]
fn hud_event_log_has_a_line_for_every_event() {
    let Some(godot) = godot_binary() else {
        return;
    };

    run_script(
        &godot,
        Project::Game,
        "hud_event_log.gd",
        write_fixtures().to_str().unwrap(),
        "HUD_EVENT_LOG_OK",
    );
}

#[test]
fn every_sound_hook_has_a_file_and_repeats_are_dropped() {
    let Some(godot) = godot_binary() else {
        return;
    };

    run_script(
        &godot,
        Project::Game,
        "sfx_atmosphere.gd",
        "",
        "SFX_ATMOSPHERE_OK",
    );
}

#[test]
fn settings_keep_graphics_ignore_the_old_board_view_and_write_the_renderer_override() {
    let Some(godot) = godot_binary() else {
        return;
    };

    run_script(&godot, Project::Game, "settings_test.gd", "", "SETTINGS_OK");
}

#[test]
fn web_build_finds_its_api_under_the_page_path_and_signs_in_with_pkce() {
    let Some(godot) = godot_binary() else {
        return;
    };

    run_script(
        &godot,
        Project::Game,
        "web_login_test.gd",
        "",
        "WEB_LOGIN_OK",
    );
}

#[test]
fn desktop_build_signs_in_through_a_loopback_listener_and_keeps_its_tokens() {
    let Some(godot) = godot_binary() else {
        return;
    };

    run_script(
        &godot,
        Project::Game,
        "desktop_login_test.gd",
        "",
        "DESKTOP_LOGIN_OK",
    );
}

#[test]
fn connect_screen_on_the_desktop_offers_sign_in_on_a_server_without_guests() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let runtime = test_runtime();
    let keycloak = KeycloakConfig {
        // Never contacted: the desktop client only reads the published sign-in.
        issuer: "http://127.0.0.1:1/realms/test".to_owned(),
        audience: "settlers-island".to_owned(),
        client_id: Some("settlers-island-web".to_owned()),
        jwks_failure_backoff: Duration::from_secs(1),
    };
    let server = start_server_with(
        &runtime,
        Config {
            keycloak: Some(keycloak),
            ..Config::new(None)
        },
    );

    run_script(
        &godot,
        Project::Game,
        "connect_guests_off_test.gd",
        &server,
        "CONNECT_GUESTS_OFF_OK",
    );
}

#[test]
fn connect_screen_offers_guest_play_and_sign_in_together_when_the_server_has_both() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let runtime = test_runtime();
    let secret = || SessionSecret::new((0..32).collect::<Vec<u8>>()).unwrap();
    let both = start_server_with(
        &runtime,
        Config {
            keycloak: Some(KeycloakConfig {
                // Never contacted: the desktop client only reads the published sign-in.
                issuer: "http://127.0.0.1:1/realms/test".to_owned(),
                audience: "settlers-island".to_owned(),
                client_id: Some("settlers-island-web".to_owned()),
                jwks_failure_backoff: Duration::from_secs(1),
            }),
            ..Config::new(Some(secret()))
        },
    );
    let guests_only = start_server_with(&runtime, Config::new(Some(secret())));

    for (server, expected) in [(&both, "account"), (&guests_only, "guest")] {
        run_script_with(
            &godot,
            Project::Game,
            "connect_guests_both_test.gd",
            &[server, expected],
            "CONNECT_BOTH_OK",
        );
    }
}

#[test]
fn clay_kit_builds_every_piece_and_dice_faces_show_their_value() {
    let Some(godot) = godot_binary() else {
        return;
    };

    run_script(&godot, Project::Game, "clay_kit_test.gd", "", "CLAY_KIT_OK");
}

#[test]
fn net_goes_online_after_a_failed_start() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let runtime = test_runtime();
    let server = start_server(&runtime, None);

    run_script(
        &godot,
        Project::Game,
        "net_reconnect.gd",
        &server,
        "NET_RECONNECT_OK",
    );
}

#[test]
fn a_guest_can_sign_out_and_is_not_connected_again() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let runtime = test_runtime();
    let server = start_server(&runtime, None);

    run_script(
        &godot,
        Project::Game,
        "guest_sign_out_test.gd",
        &server,
        "GUEST_SIGN_OUT_OK",
    );
}

#[test]
fn signing_out_of_a_lobby_room_leaves_the_lobby_first() {
    let Some(godot) = godot_binary() else {
        return;
    };

    run_script(
        &godot,
        Project::Game,
        "lobby_room_sign_out_test.gd",
        "",
        "LOBBY_ROOM_SIGN_OUT_OK",
    );
}

#[test]
fn a_guest_can_save_the_games_as_an_account() {
    let Some(godot) = godot_binary() else {
        return;
    };

    run_script(
        &godot,
        Project::Game,
        "guest_upgrade_test.gd",
        "",
        "GUEST_UPGRADE_OK",
    );
}

#[test]
fn net_replaces_a_refused_stored_token_with_a_fresh_guest_session() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let runtime = test_runtime();
    let server = start_server(&runtime, None);

    run_script(
        &godot,
        Project::Game,
        "net_stale_token.gd",
        &server,
        "NET_STALE_TOKEN_OK",
    );
}

#[test]
fn screens_take_their_limits_from_the_protocol() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let runtime = test_runtime();
    let fixture = json!({
        "server": start_server(&runtime, None),
        "invalid_name_message": ErrorCode::InvalidName.description(),
    });
    let fixture_path = Path::new(env!("CARGO_TARGET_TMPDIR")).join("godot-screen-limits.json");
    fs::write(&fixture_path, fixture.to_string()).unwrap();

    run_script(
        &godot,
        Project::Game,
        "screen_limits.gd",
        fixture_path.to_str().unwrap(),
        "SCREEN_LIMITS_OK",
    );
}

#[test]
fn committed_theme_matches_a_fresh_build() {
    let Some(godot) = godot_binary() else {
        return;
    };
    // The build overwrites the theme, so it runs in a copy of the imported project.
    let root = fresh_root("theme");
    let project = root.join("project");
    copy_tree(
        &project_root(&godot, Project::Game).join("project"),
        &project,
        true,
    );
    run_godot(
        &godot,
        &root,
        &root.join("home"),
        &["-s", "tools/build_theme.gd"],
    );

    let theme = Path::new("theme/main_theme.tres");
    let committed = fs::read(default_client_directory().join(theme)).unwrap();
    let rebuilt = fs::read(project.join(theme)).unwrap();
    assert!(
        committed == rebuilt,
        "game/theme/main_theme.tres is stale: run `godot --headless --path game -s tools/build_theme.gd`"
    );
}

#[test]
fn error_codes_read_as_plain_sentences_and_connection_trouble_shows_a_notice() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let root = project_root(&godot, Project::Game);
    let home = root.join("homes").join("error_notice_test.gd");
    let output = run_godot(&godot, root, &home, &["-s", "error_notice_test.gd"]);
    assert!(output.contains("NOTICE_TEST_OK"), "{output}");
}

fn tide_settings(seats: u8, seed: u64) -> GameSettings {
    GameSettings {
        seats,
        points_to_win: Ruleset::TideAndWatchfires.default_points_to_win(),
        seed,
        rules: RuleOptions::default(),
        scenario: Scenario::Classic,
        ruleset: Ruleset::TideAndWatchfires,
    }
}

fn tide_bot_game(seats: u8, seed: u64) -> (GameSettings, Vec<settler_island_game::RecordEntry>) {
    let settings = tide_settings(seats, seed);
    let bots = (0..seats)
        .map(|seat| create_bot(Difficulty::Heuristic, u64::from(seat)))
        .collect();
    let outcome = play_game(settings.clone(), bots, 6000).unwrap();
    (settings, outcome.record.entries)
}

/// The first state of a heuristic Tide and Watchfires game (seeds tried in turn) where a seat may act as `wanted`.
fn tide_state_offering(seats: u8, wanted: impl Fn(&Action) -> bool) -> Value {
    for seed in 1..40 {
        let (settings, entries) = tide_bot_game(seats, seed);
        let mut game = Game::new(settings).unwrap();
        for entry in &entries {
            for seat in game.pending_seats() {
                if game.legal_actions(seat).iter().any(&wanted) {
                    return game_started(&game, seat);
                }
            }
            game.apply(entry.seat, entry.action.clone().unwrap())
                .unwrap();
        }
    }
    panic!("no Tide and Watchfires game offered the action");
}

/// A Tide and Watchfires game two thirds through, as the seat on the move sees it.
fn tide_middle(seats: u8) -> Value {
    let (settings, entries) = tide_bot_game(seats, 5);
    let middle = replay(
        Game::new(settings).unwrap(),
        &entries[..entries.len() * 2 / 3],
    )
    .unwrap();
    game_started(&middle, middle.pending_seats()[0])
}

/// Mid-game Tide and Watchfires tables at 3 to 6 seats, the first states offering each board-picked action of the
/// mode, and a fresh classic game that must look as it always did.
fn tide_fixtures() -> Value {
    let board_target = |targets: &[ProgressTarget]| {
        !targets.is_empty()
            && targets.iter().all(|target| {
                matches!(
                    target,
                    ProgressTarget::Tile { .. }
                        | ProgressTarget::Corner { .. }
                        | ProgressTarget::Edge { .. }
                )
            })
    };
    let classic = Game::new(GameSettings {
        seats: 4,
        points_to_win: 10,
        seed: 23,
        rules: RuleOptions::default(),
        scenario: Scenario::Classic,
        ruleset: Ruleset::Classic,
    })
    .unwrap();
    json!({
        "middle": {
            "3": tide_middle(3), "4": tide_middle(4), "5": tide_middle(5), "6": tide_middle(6),
        },
        "offers": {
            "BuildWatchfire": tide_state_offering(4, |action| matches!(action, Action::BuildWatchfire { .. })),
            "RaiseWatchfire": tide_state_offering(4, |action| matches!(action, Action::RaiseWatchfire { .. })),
            "LightWatchfire": tide_state_offering(4, |action| matches!(action, Action::LightWatchfire { .. })),
            "MoveWatchfire": tide_state_offering(4, |action| matches!(action, Action::MoveWatchfire { .. })),
            "ChaseRobber": tide_state_offering(4, |action| matches!(action, Action::ChaseRobber { .. })),
            "BuildWall": tide_state_offering(4, |action| matches!(action, Action::BuildWall { .. })),
            "PlaceLandmark": tide_state_offering(4, |action| matches!(action, Action::PlaceLandmark { .. })),
            "FloodCity": tide_state_offering(4, |action| matches!(action, Action::FloodCity { .. })),
            "PlayProgress": tide_state_offering(4, |action| matches!(action, Action::PlayProgress { targets, .. } if board_target(targets))),
        },
        "classic": game_started(&classic, classic.pending_seats()[0]),
    })
}

#[test]
fn tide_table_renders_its_pieces_places_the_gauge_clear_and_picks_its_actions() {
    let Some(godot) = godot_binary() else {
        return;
    };
    let fixtures_path = Path::new(env!("CARGO_TARGET_TMPDIR")).join("godot-tide-fixtures.json");
    fs::write(&fixtures_path, tide_fixtures().to_string()).unwrap();

    run_script(
        &godot,
        Project::Game,
        "tide_table_test.gd",
        fixtures_path.to_str().unwrap(),
        "TIDE_TABLE_OK",
    );
}
