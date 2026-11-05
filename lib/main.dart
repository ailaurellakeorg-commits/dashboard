import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'config/app_theme.dart';
import 'repositories/census_repository.dart';
import 'repositories/job_hours_repository.dart';
import 'repositories/labor_directory_repository.dart';
import 'repositories/time_tracking_repository.dart';
import 'ui/screens/dashboard/bloc/dashboard_bloc.dart';
import 'ui/screens/dashboard_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const LaurelLakeDashboardApp());
}

class LaurelLakeDashboardApp extends StatelessWidget {
  const LaurelLakeDashboardApp({
    super.key,
    this.now,
    this.laborDirectoryRepository,
    this.timeTrackingRepository,
    this.censusRepository,
    this.jobHoursRepository,
  });

  final DateTime Function()? now;
  final LaborDirectoryRepository? laborDirectoryRepository;
  final TimeTrackingRepository? timeTrackingRepository;
  final CensusRepository? censusRepository;
  final JobHoursRepository? jobHoursRepository;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Laurel Lake | Executive Dashboard',
    debugShowCheckedModeBanner: false,
    theme: AppTheme.light,
    home: RepositoryProvider<LaborDirectoryRepository>(
      create: (_) =>
          laborDirectoryRepository ?? const HttpLaborDirectoryRepository(),
      child: RepositoryProvider<TimeTrackingRepository>(
        create: (_) =>
            timeTrackingRepository ?? const HttpTimeTrackingRepository(),
        child: RepositoryProvider<CensusRepository>(
          create: (_) => censusRepository ?? const HttpCensusRepository(),
          child: RepositoryProvider<JobHoursRepository>(
            create: (_) => jobHoursRepository ?? const HttpJobHoursRepository(),
            child: BlocProvider(
              create: (_) => DashboardBloc(now: now),
              child: const DashboardScreen(),
            ),
          ),
        ),
      ),
    ),
  );
}
