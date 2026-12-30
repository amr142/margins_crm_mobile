import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import 'unit_detail_screen.dart';
import '../../l10n/l10n.dart';

/// Stack plan: filter by project, building and status; units grouped by
/// building and floor (top floor first) and colored by status.
class UnitsScreen extends StatefulWidget {
  const UnitsScreen({
    super.key,
    this.pickForQuotation = false,
    this.clientName,
  });

  /// Opened from a lead to choose the unit of an offer.
  final bool pickForQuotation;

  /// The lead's name, put on the offer PDF.
  final String? clientName;

  @override
  State<UnitsScreen> createState() => _UnitsScreenState();
}

class _UnitsScreenState extends State<UnitsScreen> {
  List<Choice> _projects = const [];
  int? _projectId;
  int? _buildingId;
  UnitStatus? _filter = UnitStatus.free;
  String _code = '';
  Future<List<Choice>>? _buildings;
  Future<List<Unit>>? _units;
  Object? _startError;

  @override
  void initState() {
    super.initState();
    _start();
  }

  /// Opens on the user's default project (Odoo Preferences), else the first project.
  Future<void> _start() async {
    final backend = backendOf(context);
    try {
      final projects = await backend.projects();
      int? preferred;
      try {
        preferred = await backend.defaultProjectId();
      } catch (_) {
        preferred = null;
      }
      if (!mounted) return;
      setState(() {
        _projects = projects;
        _projectId = projects.any((p) => p.id == preferred)
            ? preferred
            : (projects.isEmpty ? null : projects.first.id);
        _load();
      });
    } catch (error) {
      if (mounted) setState(() => _startError = error);
    }
  }

  void _load() {
    final backend = backendOf(context);
    _buildings = backend.buildings(projectId: _projectId);
    _units = backend.units(projectId: _projectId, buildingId: _buildingId);
  }

  void _pickProject(int? id) {
    setState(() {
      _projectId = id;
      _buildingId = null;
      _load();
    });
  }

  void _pickBuilding(int? id) {
    setState(() {
      _buildingId = id;
      _units = backendOf(context)
          .units(projectId: _projectId, buildingId: _buildingId);
    });
  }

  Future<void> _reload() async {
    if (_startError != null) {
      setState(() => _startError = null);
      return _start();
    }
    setState(_load);
    await _units?.catchError((_) => <Unit>[]);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: widget.pickForQuotation
          ? AppBar(title: Text(tr('Choose a unit')))
          : null,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!widget.pickForQuotation)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: Text(tr('Units'), style: AppText.display(26)),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
              child: DropdownButtonFormField<int?>(
                key: ValueKey('project-$_projectId-${_projects.length}'),
                initialValue: _projectId,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: tr('Project'),
                  fillColor: AppColors.surface,
                  prefixIcon: Icon(
                    Icons.apartment_rounded,
                    color: AppColors.goldDark,
                  ),
                ),
                items: [
                  for (final project in _projects)
                    DropdownMenuItem<int?>(
                      value: project.id,
                      child: Text(
                        project.name,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  DropdownMenuItem<int?>(
                    value: null,
                    child: Text(tr('All projects')),
                  ),
                ],
                onChanged: _pickProject,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: TextField(
                onChanged: (value) =>
                    setState(() => _code = value.trim().toLowerCase()),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: tr('Unit code, e.g. C202'),
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    color: AppColors.muted,
                  ),
                  fillColor: AppColors.surface,
                ),
              ),
            ),
            if (_buildings != null)
              FutureBuilder<List<Choice>>(
                future: _buildings,
                builder: (context, snapshot) {
                  final buildings = snapshot.data ?? const <Choice>[];
                  if (buildings.length < 2) return const SizedBox(height: 4);
                  return SizedBox(
                    height: 52,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      children: [
                        Pill(
                          label: tr('All buildings'),
                          soft: true,
                          selected: _buildingId == null,
                          onTap: () => _pickBuilding(null),
                        ),
                        for (final building in buildings) ...[
                          const SizedBox(width: 8),
                          Pill(
                            label: building.name,
                            soft: true,
                            selected: _buildingId == building.id,
                            onTap: () => _pickBuilding(building.id),
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.gold,
                onRefresh: _reload,
                child: _startError != null
                    ? ListView(
                        children: [
                          ErrorState(
                            message: errorText(_startError!),
                            onRetry: _reload,
                          ),
                        ],
                      )
                    : _units == null
                    ? const Center(
                        child: CircularProgressIndicator(color: AppColors.gold),
                      )
                    : AsyncBody<List<Unit>>(
                        future: _units,
                        onRetry: _reload,
                        builder: (context, units) => _plan(units),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _plan(List<Unit> allUnits) {
    final units = _code.isEmpty
        ? allUnits
        : allUnits.where((u) => u.code.toLowerCase().contains(_code)).toList();
    int count(UnitStatus? status) => status == null
        ? units.length
        : units.where((u) => u.status == status).length;
    // building -> floor -> units; buildings by name, floors top to bottom
    final byBuilding = <String, Map<String, List<Unit>>>{};
    final floorOrder = <String, int>{};
    for (final unit in units) {
      final building = unit.building ?? 'Units';
      final floor = unit.floor ?? '-';
      byBuilding
          .putIfAbsent(building, () => {})
          .putIfAbsent(floor, () => [])
          .add(unit);
      floorOrder['$building/$floor'] = unit.floorSequence;
    }
    final buildingNames = byBuilding.keys.toList()..sort();
    final showBuildingTitles = buildingNames.length > 1;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final status in [
                null,
                UnitStatus.free,
                UnitStatus.pending,
                UnitStatus.reserved,
                UnitStatus.sold,
              ]) ...[
                Pill(
                  label: status == null
                      ? tr('All')
                      : unitStatusStyle(status).$3,
                  trailing: '${count(status)}',
                  selected: _filter == status,
                  onTap: () => setState(() => _filter = status),
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
        ),
        const SizedBox(height: 6),
        if (units.isEmpty)
          EmptyState(
            icon: Icons.apartment_outlined,
            title: tr('No unit in this project'),
          ),
        for (final building in buildingNames) ...[
          if (showBuildingTitles)
            Padding(
              padding: const EdgeInsets.only(top: 14, bottom: 2),
              child: Row(
                children: [
                  const Icon(
                    Icons.business_rounded,
                    size: 18,
                    color: AppColors.goldDark,
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text(building, style: AppText.display(18))),
                  Text(
                    tr('{count} available', {
                      'count': byBuilding[building]!.values
                          .expand((u) => u)
                          .where((u) => u.status == UnitStatus.free)
                          .length,
                    }),
                    style: AppText.body(12, color: AppColors.muted),
                  ),
                ],
              ),
            ),
          for (final floor
              in byBuilding[building]!.keys.toList()..sort(
                (a, b) => (floorOrder['$building/$b'] ?? 0).compareTo(
                  floorOrder['$building/$a'] ?? 0,
                ),
              )) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 8, top: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      floor,
                      style: AppText.body(13, weight: FontWeight.w600),
                    ),
                  ),
                  Text(
                    tr('{count} available', {
                      'count': byBuilding[building]![floor]!
                          .where((u) => u.status == UnitStatus.free)
                          .length,
                    }),
                    style: AppText.body(13, color: AppColors.muted),
                  ),
                ],
              ),
            ),
            GridView.count(
              crossAxisCount: 5,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 6,
              crossAxisSpacing: 6,
              childAspectRatio: 1.05,
              children: [
                for (final unit in byBuilding[building]![floor]!)
                  _UnitTile(
                    unit: unit,
                    dim: _filter != null && unit.status != _filter,
                    onTap: () => _open(unit),
                  ),
              ],
            ),
          ],
        ],
      ],
    );
  }

  void _open(Unit unit) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            UnitDetailScreen(unitId: unit.id, clientName: widget.clientName),
      ),
    );
  }
}

class _UnitTile extends StatelessWidget {
  const _UnitTile({required this.unit, required this.dim, required this.onTap});

  final Unit unit;
  final bool dim;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, label) = unitStatusStyle(unit.status);
    return Opacity(
      opacity: dim ? 0.3 : 1,
      child: Semantics(
        label:
            '${unit.code}, $label${unit.area == null ? '' : ', ${unit.area!.round()} square meters'}',
        button: true,
        child: Material(
          color: bg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: fg.withValues(alpha: 0.35)),
          ),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(12),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  unit.code,
                  style: AppText.body(12, color: fg, weight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (unit.area != null)
                  Text(
                    '${unit.area!.round()} m²',
                    style: AppText.body(11, color: fg),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
