import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import 'pages/ai_chat.dart';
import 'pages/capture.dart';
import 'pages/dashboard.dart';
import 'pages/ideas.dart';
import 'pages/income.dart';
import 'pages/marketing.dart';
import 'pages/notes.dart';
import 'pages/projects.dart';
import 'pages/settings.dart';
import 'pages/workspace_hub.dart';

Future<T?> openPage<T>(BuildContext context, Widget page) => Navigator.of(context).push<T>(MaterialPageRoute(builder: (_) => page));

class Shell extends ConsumerStatefulWidget {
  const Shell({super.key});
  @override
  ConsumerState<Shell> createState() => ShellState();
}

class ShellState extends ConsumerState<Shell> {
  int index = 0;

  static const _dest = [
    (Icons.space_dashboard_outlined, Icons.space_dashboard_rounded, 'Beranda'),
    (Icons.workspaces_outline, Icons.workspaces_rounded, 'Workspace'),
    (Icons.sticky_note_2_outlined, Icons.sticky_note_2_rounded, 'Catatan'),
    (Icons.auto_awesome_outlined, Icons.auto_awesome, 'AI'),
    (Icons.settings_outlined, Icons.settings_rounded, 'Pengaturan'),
  ];

  void go(int i) => setState(() => index = i);

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 840;
    final pages = [DashboardPage(onNavigate: go), const WorkspaceHubPage(), const NotesPage(), const AiChatPage(), const SettingsPage()];
    final body = AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOutCubic,
      child: KeyedSubtree(key: ValueKey(index), child: pages[index]),
    );
    final fab = index <= 2
        ? FloatingActionButton.extended(
            heroTag: 'create',
            onPressed: () => showCreateMenu(context, ref),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Buat'),
          )
        : null;
    if (wide) {
      return Scaffold(
        floatingActionButton: fab,
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: index,
              onDestinationSelected: go,
              labelType: NavigationRailLabelType.all,
              leading: Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 20),
                child: Column(
                  children: [
                    ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.asset('assets/brand/logo.png', width: 44, height: 44)),
                    const SizedBox(height: 16),
                    FloatingActionButton.small(heroTag: 'capture', onPressed: () => showQuickCapture(context, ref), child: const Icon(Icons.bolt_rounded)),
                  ],
                ),
              ),
              destinations: [for (final d in _dest) NavigationRailDestination(icon: Icon(d.$1), selectedIcon: Icon(d.$2), label: Text(d.$3))],
            ),
            const VerticalDivider(width: 1),
            Expanded(child: body),
          ],
        ),
      );
    }
    return Scaffold(
      body: body,
      floatingActionButton: fab,
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: go,
        destinations: [for (final d in _dest) NavigationDestination(icon: Icon(d.$1), selectedIcon: Icon(d.$2), label: d.$3)],
      ),
    );
  }
}

Future<void> showCreateMenu(BuildContext context, WidgetRef ref, {String? workspaceId}) {
  final items = [
    (Icons.bolt_rounded, 'Quick Capture', 'Tuang pikiran ke Inbox', Brand.amber, () => showQuickCapture(context, ref, workspaceId: workspaceId)),
    (Icons.lightbulb_rounded, 'Ide', 'Idea Lab', Brand.violet, () => openPage(context, IdeaPage(workspaceId: workspaceId))),
    (Icons.sticky_note_2_rounded, 'Catatan', 'Smart Notes', const Color(0xFF0EA5E9), () => openPage(context, NoteEditor(workspaceId: workspaceId))),
    (Icons.rocket_launch_rounded, 'Proyek', 'Rencana & progress', Brand.emerald, () => createProject(context, ref, workspaceId: workspaceId)),
    (Icons.campaign_rounded, 'Strategi', 'Marketing Lab', const Color(0xFFEC4899), () => openPage(context, StrategyPage(workspaceId: workspaceId))),
    (Icons.task_alt_rounded, 'Tugas', 'To-do cepat', const Color(0xFF6366F1), () => showTaskEditor(context, ref, workspaceId: workspaceId)),
    (Icons.payments_rounded, 'Pemasukan', 'Catat pendapatan', const Color(0xFF14B8A6), () => showIncomeEntryEditor(context, ref)),
    (Icons.flag_rounded, 'Target', 'Target pendapatan bulanan', Brand.rose, () => openPage(context, const IncomeTargetPage())),
  ];
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: GridView.count(
          shrinkWrap: true,
          crossAxisCount: MediaQuery.sizeOf(c).width > 600 ? 4 : 2,
          childAspectRatio: MediaQuery.sizeOf(c).width > 600 ? 2.3 : 1.9,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          children: [
            for (final it in items)
              Card(
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () {
                    Navigator.pop(c);
                    it.$5();
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(color: it.$4.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(10)),
                          child: Icon(it.$1, color: it.$4, size: 20),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(it.$2, style: const TextStyle(fontWeight: FontWeight.w700)),
                              Text(it.$3, style: Theme.of(c).textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
