/// DevConnect Flutter SDK: network, logs, state, storage, performance and
/// errors in the DevConnect Manage Tool desktop app.
///
/// ## Quick Start (1 call in main.dart):
/// ```dart
/// void main() async {
///   await DevConnect.initAndRunApp(
///     appName: 'MyApp',
///     runApp: () async => runApp(const MyApp()),
///   );
/// }
/// ```
///
/// HTTP through dart:io (the http package, Dio's default adapter, Chopper…)
/// is captured with no more setup.
///
/// ## With Dio (Dio's own view, mocks before any connection, breakpoints):
/// ```dart
/// final dc = DevConnect.dioInterceptor(
///     responseFactory: Response.new, errorFactory: DioException.new);
/// dio.interceptors.add(InterceptorsWrapper(
///     onRequest: dc.onRequest, onResponse: dc.onResponse, onError: dc.onError));
/// ```
///
/// ## With Riverpod:
/// ```dart
/// final class DevConnectObserver extends ProviderObserver
///     with DevConnectRiverpodObserver {}
///
/// ProviderScope(observers: [DevConnectObserver()], child: const MyApp());
/// ```
///
/// ## With BLoC:
/// ```dart
/// class AppBlocObserver extends BlocObserver {
///   @override
///   void onChange(BlocBase bloc, Change change) {
///     super.onChange(bloc, change);
///     DevConnect.reportBlocChange(
///       blocName: bloc.runtimeType.toString(),
///       fromState: change.currentState.toString(),
///       toState: change.nextState.toString(),
///     );
///   }
/// }
///
/// Bloc.observer = AppBlocObserver();
/// ```
library;

export 'src/devconnect.dart';
export 'src/devconnect_client.dart';
export 'src/storage_adapter.dart';
export 'src/interceptors/network/dio_interceptor.dart';
export 'src/interceptors/network/getx_interceptor.dart';
export 'src/interceptors/network/http_client_interceptor.dart';
export 'src/interceptors/network/grpc/devconnect_grpc.dart' show GrpcCallEnd;
export 'src/interceptors/logging/log_interceptor.dart';
export 'src/interceptors/logging/loggy_interceptor.dart';
export 'src/interceptors/navigation/navigation_observer.dart';
export 'src/interceptors/network/websocket/devconnect_websocket.dart';
export 'src/interceptors/state/getx_observer.dart';
export 'src/interceptors/state/riverpod_observer.dart';
export 'src/reporters/storage/drift_reporter.dart';
export 'src/reporters/storage/isar_reporter.dart';
export 'src/reporters/logging/log_reporter.dart';
export 'src/reporters/storage/mmkv_reporter.dart';
export 'src/reporters/storage/secure_storage_reporter.dart';
export 'src/reporters/state/signals_observer.dart';
export 'src/reporters/storage/storage_reporter.dart';
export 'src/wrappers/key_value/shared_preferences_wrapper.dart';
export 'src/wrappers/key_value/shared_preferences_async_wrapper.dart';
export 'src/wrappers/key_value/shared_preferences_cached_wrapper.dart';
export 'src/wrappers/key_value/hive_box_wrapper.dart';
export 'src/wrappers/key_value/secure_storage_wrapper.dart';
export 'src/wrappers/key_value/mmkv_wrapper.dart';
export 'src/wrappers/database/sembast_wrapper.dart';
export 'src/wrappers/database/realm_wrapper.dart';
export 'src/wrappers/database/isar_wrapper.dart';
