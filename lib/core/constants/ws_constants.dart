class WsMessageTypes {
  // Server -> Client
  static const String serverHello = 'server:hello';
  static const String serverHandshakeAck = 'server:handshake_ack';
  static const String serverPing = 'server:ping';
  static const String serverStorageRequestAll = 'server:storage:request_all';
  static const String serverStorageWrite = 'server:storage:write';
  static const String serverStorageDelete = 'server:storage:delete';
  static const String serverStorageClear = 'server:storage:clear';

  /// Deep link: the app opens the URL as if one of its links was tapped.
  static const String serverOpenUrl = 'server:open_url';

  /// React Native: opens the dev menu (⌘D / ⌘M).
  static const String serverDevMenu = 'server:dev_menu';

  /// `{latencyMs, offline}` applied to the app's own HTTP traffic.
  static const String serverNetworkThrottle = 'server:network:throttle';

  /// `{requestId, method, url, headers, body}`: send a request again.
  static const String serverNetworkReplay = 'server:network:replay';

  /// Asks for a `client:layout:snapshot` (screenshot + view tree).
  static const String serverLayoutCapture = 'server:layout:capture';
  static const String serverDatabaseQuery = 'server:database:query';
  static const String serverDatabaseRequestSchema =
      'server:database:request_schema';
  static const String serverReduxDispatch = 'server:redux:dispatch';
  static const String serverStateRestore = 'server:state:restore';
  static const String serverCustomCommand = 'server:custom:command';
  /// Generic reload trigger — Flutter calls
  /// `WidgetsBinding.reassembleApplication()`, RN calls
  /// `DevSettings.reload()`, Android recreates the Activity.
  static const String serverReload = 'server:reload';
  /// Heavier restart trigger — Flutter-only, used for "Hot Restart"
  /// semantics (full widget tree + state reset). RN and Android treat this
  /// as a no-op (Android already destroys state on `recreate`; RN has no
  /// notion of a lighter-vs-heavier reload).
  static const String serverHotRestart = 'server:hot_restart';
  // Round 4: Mock server push. Message types must match what the SDKs
  // listen for — see client_sdks/devconnect_{flutter,react-native,android}.
  static const String serverMockRulesInstall = 'server:mock_rules_update';
  static const String serverMockRulesClear = 'server:mock:clear';
  static const String serverMockRuleToggle = 'server:mock:toggle';

  /// Asks for the next [clientChunk] of a message.
  static const String serverChunkAck = 'server:chunk_ack';

  /// `{rules: [{id, enabled, method, urlPattern, stage}]}` replaces the
  /// app's breakpoint rules.
  static const String serverBreakpointsUpdate = 'server:breakpoints:update';

  /// `{hitId, action, request?, response?}` releases a held request.
  static const String serverBreakpointResume = 'server:breakpoint:resume';

  // Client -> Server
  static const String clientHandshake = 'client:handshake';

  /// A piece of a message too big to send whole (the React Native SDK's).
  static const String clientChunk = 'client:chunk';
  static const String clientPong = 'client:pong';
  static const String clientNetworkRequestStart =
      'client:network:request_start';
  static const String clientNetworkRequestComplete =
      'client:network:request_complete';
  static const String clientStateChange = 'client:state:change';
  static const String clientStateSnapshot = 'client:state:snapshot';
  static const String clientLog = 'client:log';
  static const String clientStorageOperation = 'client:storage:operation';
  static const String clientStorageAllData = 'client:storage:all_data';
  static const String clientDatabaseQueryResult =
      'client:database:query_result';
  static const String clientDatabaseSchema = 'client:database:schema';
  static const String clientLayoutSnapshot = 'client:layout:snapshot';
  static const String clientBenchmark = 'client:benchmark';
  static const String clientCustom = 'client:custom';
  static const String clientCustomCommandResult =
      'client:custom:command_result';

  /// The custom commands the app registered — sent after the handshake and
  /// whenever one is added.
  static const String clientCustomCommands = 'client:custom:commands';
  static const String clientPerformanceMetric =
      'client:performance:metric';
  static const String clientMemoryLeak = 'client:memory:leak';
  static const String clientDisplay = 'client:display';
  static const String clientAsyncOperation = 'client:async:operation';
  static const String clientError = 'client:error';
  static const String clientCrash = 'client:crash';

  // Round 2: extended state managers (Flutter BLoC, Provider, RN React
  // Query, RN Apollo)
  static const String clientBlocChange = 'client:bloc_change';
  static const String clientProviderUpdate = 'client:provider_update';
  static const String clientReactQueryChange = 'client:react_query_change';
  static const String clientApolloOperation = 'client:apollo_operation';

  // Round 3: protocol inspectors (GraphQL, WebSocket, gRPC).
  // All three SDKs send ws_open / ws_frame / ws_close as the lifecycle
  // events for a single WebSocket connection — the desktop groups
  // frames by `connectionId` so the panel renders open → frames →
  // close as one row.
  static const String clientGraphqlOperation = 'client:graphql_operation';
  static const String clientGraphqlResponse = 'client:graphql_response';
  static const String clientWebsocketOpen = 'client:ws_open';
  static const String clientWebsocketFrame = 'client:ws_frame';
  static const String clientWebsocketClose = 'client:ws_close';

  // gRPC: Android SDK emits start/end pairs (matching the HTTP
  // round-trip pattern). The desktop merges them into one GrpcCallEntry
  // keyed by `callId`; legacy `client:grpc_call` is kept as a fallback
  // for older SDKs that ship a single combined event.
  static const String clientGrpcCallStart = 'client:grpc_call_start';
  static const String clientGrpcCallEnd = 'client:grpc_call_end';
  static const String clientGrpcCall = 'client:grpc_call';

  // Per-step benchmark events emitted by the Flutter SDK in addition
  // to the full `client:benchmark` summary. Lets the desktop show
  // fine-grained frame / event timings as they happen.
  static const String clientBenchmarkStep = 'client:benchmark:step';

  // Round 4: mock server audit
  static const String clientMockedRequest = 'client:mocked_request';

  static const String clientSourceMapUpload = 'client:source_map_upload';

  /// `{command}`: the app applied a command that has no result message.
  static const String clientCommandAck = 'client:command_ack';

  /// `{command, reason}`: the app refused or failed a command.
  static const String clientCommandRejected = 'client:command_rejected';

  /// A request held by a breakpoint until `server:breakpoint:resume`.
  static const String clientBreakpointHit = 'client:breakpoint:hit';

  /// `{hitId}`: the app stopped waiting and let the request go on.
  static const String clientBreakpointTimeout = 'client:breakpoint:timeout';
}
