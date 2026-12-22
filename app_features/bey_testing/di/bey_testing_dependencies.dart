import 'package:clasher_st/core/init_injection/injection.dart';
import 'package:clasher_st/features/bey_testing/data/bey_tests_local_ds.dart';
import 'package:clasher_st/features/bey_testing/data/bey_tests_remote_ds.dart';
import 'package:clasher_st/features/bey_testing/data/bey_tests_repository_impl.dart';
import 'package:clasher_st/features/bey_testing/domain/repositories/bey_tests_repository.dart';
import 'package:clasher_st/features/bey_testing/presentation/cubit/bey_tests_cubit.dart';
import 'package:clasher_st/features/bey_testing/presentation/cubit/test_session_cubit.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Call `BeyTestingDependencies.init()` from your injection setup, next to
/// the other features' init() calls. The Hive box opens itself on first
/// use, so injection.dart needs no box changes.
class BeyTestingDependencies {
  const BeyTestingDependencies._();

  static void init() {
    sl.registerLazySingleton<BeyTestsLocalDataSource>(
        () => BeyTestsLocalDataSource());
    sl.registerLazySingleton<BeyTestsRemoteDataSource>(
        () => BeyTestsRemoteDataSource(sl<SupabaseClient>()));
    sl.registerLazySingleton<BeyTestsRepository>(
        () => BeyTestsRepositoryImpl(sl(), sl()));

    // The list is app-wide (it refreshes itself from repository changes);
    // each opened test gets its own cubit, keyed by test id.
    sl.registerLazySingleton<BeyTestsCubit>(() => BeyTestsCubit(sl()));
    sl.registerFactoryParam<TestSessionCubit, String, void>(
        (id, _) => TestSessionCubit(sl(), id));
  }
}
