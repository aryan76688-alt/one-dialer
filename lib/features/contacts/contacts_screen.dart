import 'dart:ui' show lerpDouble;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_contacts/flutter_contacts.dart';

import '../../app/layout.dart';
import '../../app/main_shell.dart' show navDock;
import '../../core/contacts/contacts_repository.dart';
import '../../core/haptics/haptics.dart';
import '../../core/prefs/dialer_prefs.dart';
import '../../theme/one_ui_scroll.dart';
import '../../theme/one_ui_theme.dart';
import '../../widgets/cos_dialog.dart';
import '../../widgets/letter_avatar.dart';
import '../../widgets/one_ui_floating_action_bar.dart';
import '../../widgets/one_ui_floating_menu.dart';
import '../../widgets/one_ui_group_card.dart';
import '../../widgets/one_ui_toast.dart';
import '../../widgets/call_glass.dart';
import '../in_call/call_controls.dart';
import '../../widgets/round_header_controls.dart';
import '../../widgets/select_mark.dart';
import '../search/search_screen.dart';
import '../settings/settings_screen.dart';
import '../../widgets/swipe_action.dart';
import 'call_contact.dart';
import '../vault/vault.dart';
import 'contact_actions.dart';
import 'contact_details_screen.dart';
import 'contact_sections.dart';
import 'contacts_widgets.dart';
import 'manage_contacts_screen.dart';
import 'reorder_favourites_screen.dart';
import '../../l10n/l10n.dart';

/// The Contacts tab in the Calls tab's style (ColorOS layout): glass search and menu,
/// a big title, a card with My contact card and Groups, favourites under a star, then
/// A–Z rows with a letter index. Tap opens the contact; long-press selects.
class ContactsScreen extends StatefulWidget {
  const ContactsScreen({super.key});

  @override
  State<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends State<ContactsScreen> {
  final _scroll = ScrollController();
  final _menuKey = GlobalKey();
  final _searchKey = GlobalKey();
  final _currentLetter = ValueNotifier<String?>(null);
  Set<String>? _selected; // null when not selecting

  /// Bumped when the selection changes but selection mode doesn't, so only the header
  /// and the visible rows' circles rebuild.
  final _selectionChanged = ValueNotifier(0);

  /// The big "Contacts" going under the header, where a small one takes over.
  final _collapse = TitleCollapse(titleTop: 0);

  // Fixed heights, so each section's scroll offset is known without building it.
  static const double _titleHeight = 92;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _collapse.dispose();
    _currentLetter.dispose();
    _selectionChanged.dispose();
    super.dispose();
  }

  // --- Sections, recomputed only when the contacts change ----------------------------

  (List<DialerContact>, Set<String>, List<String>)? _builtFor;
  List<DialerContact> _shown = const [];
  List<DialerContact> _favourites = const [];
  List<(String, List<DialerContact>)> _sections = const [];
  Map<String, double> _offsets = const {};

  /// The contacts Manage contacts lets through: with numbers only (unless turned off), and
  /// not only in accounts it hides.
  void _section() {
    final prefs = DialerPrefs.instance;
    final repo = ContactsRepository.instance;
    final source = prefs.onlyWithNumbers.value ? repo.contacts.value : repo.allContacts.value;
    final hidden = prefs.hiddenAccounts.value;
    final order = prefs.favouriteOrder.value;
    if (_builtFor case (final s, final h, final o)
        when identical(s, source) && identical(h, hidden) && identical(o, order)) {
      return;
    }
    _builtFor = (source, hidden, order);
    final all = _shown = hidden.isEmpty
        ? source
        : [
            for (final c in source)
              if (!(c.accounts.isEmpty ? hidden.contains('|') : c.accounts.every(hidden.contains))) c,
          ];
    _favourites = orderFavourites([
      for (final c in all)
        if (c.isFavorite) c,
    ], order);
    _sections = [if (_favourites.isNotEmpty) (kFavoritesMark, _favourites), ...sectionContacts(all)];
    // Offsets are measured below the pinned header, which is what `jumpTo` scrolls under.
    var y = _titleHeight + (_favourites.isNotEmpty ? _FavoritesStrip.height : 0);
    final cardPad = OneUIEffectsController.instance.isLiquid ? 14.0 : 0.0;
    final offsets = <String, double>{};
    for (final (letter, list) in _sections) {
      offsets[letter] = y;
      y += ContactsSectionHeader.height + list.length * ContactRow.height + cardPad;
    }
    _offsets = offsets;
  }

  void _onScroll() {
    final y = _scroll.offset + 8;
    String? current;
    for (final MapEntry(key: letter, value: offset) in _offsets.entries) {
      if (offset <= y) current = letter;
    }
    _currentLetter.value = current;
  }

  // Our details page is built around numbers; Android's shows the rest.
  void _open(DialerContact c) => c.numbers.isEmpty
      ? FlutterContacts.native.showViewer(c.id)
      : Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ContactDetailsScreen(contactId: c.id)));

  // --- Selection ---------------------------------------------------------------

  void _startSelection([DialerContact? first]) {
    Haptics.longPress();
    setState(() => _selected = {?first?.id});
    _updateDock();
  }

  void _toggleSelected(DialerContact c) {
    final s = _selected!;
    s.contains(c.id) ? s.remove(c.id) : s.add(c.id);
    _selectionChanged.value++;
    _updateDock();
  }

  void _endSelection() {
    setState(() => _selected = null);
    navDock.value = null;
  }

  /// OneSpend's selection mode: a glass bar of these actions springs in over the tab bar.
  void _updateDock() {
    final count = _selected?.length ?? 0;
    navDock.value = OneUIFloatingActionBar(
      docked: true,
      items: [
        OneUIFloatingActionBarItem(
          icon: Icons.share_outlined,
          label: context.l10n.share,
          isEnabled: count > 0,
          onTap: _shareSelected,
        ),
        OneUIFloatingActionBarItem(
          icon: CupertinoIcons.trash,
          label: context.l10n.delete,
          isEnabled: count > 0,
          onTap: _deleteSelected,
        ),
      ],
    );
  }

  bool get _allSelected => _shown.isNotEmpty && _selected?.length == _shown.length;

  /// "Select items" until something is ticked, then "N selected" (ColorOS).
  String _selectionTitle(BuildContext context) {
    final n = _selected?.length ?? 0;
    return n == 0 ? context.l10n.selectItems : context.l10n.selectedCount(n);
  }

  void _toggleSelectAll() {
    final all = _shown;
    _selected = _allSelected ? {} : {for (final c in all) c.id};
    _selectionChanged.value++;
    _updateDock();
  }

  Future<void> _shareSelected() async {
    final ids = _selected?.toList() ?? const <String>[];
    if (ids.isEmpty) return;
    final l10n = context.l10n;
    final contacts = await FlutterContacts.getAll(properties: ContactProperties.all, filter: ContactFilter.ids(ids));
    await ContactActions.shareVCards(l10n, contacts);
  }

  Future<void> _deleteSelected() async {
    final ids = _selected?.toList() ?? const <String>[];
    if (ids.isEmpty) return;
    final ok = await showCosConfirm(
      context,
      title: context.l10n.deleteContactsTitle(ids.length),
      message: context.l10n.deleteContactsMessage,
      confirmLabel: context.l10n.delete,
      destructive: true,
    );
    if (!ok) return;
    try {
      await ContactsRepository.instance.delete(ids);
    } on PlatformException {
      // Android refused (no permission to change contacts): keep the selection so they can try again.
      if (mounted) OneUIToast.show(context, context.l10n.couldNotDeleteContacts);
      return;
    }
    _endSelection();
  }

  void _openMenu() => OneUIFloatingMenu.show(
    context: context,
    anchorKey: _menuKey,
    width: 250,
    items: [
      OneUIFloatingMenuItem(label: context.l10n.select, onTap: _startSelection),
      OneUIFloatingMenuItem(label: context.l10n.privateVault, onTap: () => PrivateVault.open(context)),
      if (_favourites.length > 1)
        OneUIFloatingMenuItem(
          label: context.l10n.reorderFavourites,
          onTap: () =>
              Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ReorderFavouritesScreen())),
        ),
      OneUIFloatingMenuItem(
        label: context.l10n.manageContacts,
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ManageContactsScreen())),
      ),
      OneUIFloatingMenuItem(
        label: context.l10n.settings,
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen())),
      ),
    ],
  );

  // --- Build -------------------------------------------------------------------

  BorderRadius? _cardClip(int i, int count) {
    final top = i == 0;
    final bottom = i == count - 1;
    if (!top && !bottom) return null;
    const r = Radius.circular(OneUITheme.radiusCard);
    return BorderRadius.vertical(top: top ? r : Radius.zero, bottom: bottom ? r : Radius.zero);
  }

  Widget _buildContactRow(
    BuildContext context,
    List<DialerContact> list,
    int i, {
    BorderRadius? clipRadius,
  }) {
    final c = list[i];
    final prefs = DialerPrefs.instance;
    final quick = _selected == null && c.numbers.isNotEmpty;
    final row = ContactRow(
      contact: c,
      isLast: i == list.length - 1,
      selectMark: ValueListenableBuilder(
        valueListenable: _selectionChanged,
        builder: (context, _, _) => SelectMark(selected: _selected?.contains(c.id), end: 8),
      ),
      highlight: ValueListenableBuilder(
        valueListenable: _selectionChanged,
        builder: (context, _, _) => SelectHighlight(selected: _selected?.contains(c.id) ?? false),
      ),
      onTap: () => _selected != null ? _toggleSelected(c) : _open(c),
      onLongPress: () => _selected != null ? _toggleSelected(c) : _startSelection(c),
    );
    if (!quick || !prefs.swipeToCall.value) {
      return prefs.zeroJankMode.value ? RepaintBoundary(child: row) : row;
    }
    final swipable = Builder(
      builder: (rowContext) => SwipeAction(
        clipRadius: clipRadius,
        onCall: () => callContact(
          context,
          c,
          rule: DialerPrefs.instance.swipeSim.value,
          anchorContext: rowContext,
        ),
        onMessage: () => messageContact(context, c),
        onWhatsAppCall: () => whatsappContact(context, c, isCall: true),
        onWhatsAppMessage: () => whatsappContact(context, c, isCall: false),
        child: row,
      ),
    );
    return prefs.zeroJankMode.value ? RepaintBoundary(child: swipable) : swipable;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _selected == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _endSelection();
      },
      child: ListenableBuilder(
        listenable: Listenable.merge([
          ContactsRepository.instance.contacts,
          ContactsRepository.instance.allContacts,
          ContactsRepository.instance.hasAccess,
          DialerPrefs.instance.onlyWithNumbers,
          DialerPrefs.instance.hiddenAccounts,
          DialerPrefs.instance.favouriteOrder,
          DialerPrefs.instance.swipeToCall,
        ]),
        builder: (context, _) => _build(context),
      ),
    );
  }

  Widget _build(BuildContext context) {
    final repo = ContactsRepository.instance;
    _section();
    final all = _shown;
    final selecting = _selected != null;
    final top = MediaQuery.paddingOf(context).top;
    return Stack(
      children: [
        NotificationListener<ScrollUpdateNotification>(
          onNotification: _collapse.track,
          child: CustomScrollView(
            controller: _scroll,
            physics: const OneUIScrollPhysics(),
            slivers: [
              SliverAppBar(
                pinned: true,
                automaticallyImplyLeading: false,
                backgroundColor: Colors.transparent,
                // The page's top blur sits behind the header's pills, not over them, and follows
                // the big title down as it shifts up (ColorOS).
                flexibleSpace: TitleScrim(collapse: _collapse),
                surfaceTintColor: Colors.transparent,
                scrolledUnderElevation: 0,
                toolbarHeight: headerBarHeight(context),
                // The glass press stretches the buttons past the bar; don't cut it off.
                clipBehavior: Clip.none,
                titleSpacing: 0,
                title: ValueListenableBuilder(
                  valueListenable: _selectionChanged,
                  builder: (context, _, _) => Stack(
                    children: [
                      HeaderTitle(collapse: _collapse, text: _selectionTitle(context), hidden: !selecting),
                      scaledToWidth(
                        headerScale(context),
                        _Header(
                          selecting: selecting,
                          allSelected: _allSelected,
                          onToggleSelectAll: _toggleSelectAll,
                          onCancel: _endSelection,
                          menuKey: _menuKey,
                          searchKey: _searchKey,
                          onMenu: _openMenu,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: _titleHeight,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
                    child: ValueListenableBuilder(
                      valueListenable: _selectionChanged,
                      builder: (context, _, _) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // The big title's place; it's drawn over the list (ShiftingTitle).
                          ShiftingTitle.spacer(context),
                          const SizedBox(height: 2),
                          Text(
                            context.l10n.contactsCount(all.length),
                            style: TextStyle(fontSize: 15, color: context.palette.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (!repo.hasAccess.value)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(32, 40, 32, 0),
                    child: Column(
                      children: [
                        Text(
                          context.l10n.contactsAccessMessage,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: context.palette.textSecondary),
                        ),
                        const SizedBox(height: 16),
                        FilledButton(onPressed: repo.requestAccess, child: Text(context.l10n.allow)),
                      ],
                    ),
                  ),
                )
              else ...[
                if (_favourites.isNotEmpty)
                  SliverToBoxAdapter(
                    child: _FavoritesStrip(
                      favourites: _favourites,
                      onTap: (c) => _selected != null ? _toggleSelected(c) : _open(c),
                      onLongPress: (c) => _selected != null ? _toggleSelected(c) : _startSelection(c),
                    ),
                  ),
                for (final (letter, list) in _sections) ...[
                  SliverToBoxAdapter(child: ContactsSectionHeader(title: letter)),
                  // Lazy, fixed-extent rows: only the ones on screen are built.
                  if (OneUIEffectsController.instance.isLiquidSurface)
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                      sliver: DecoratedSliver(
                        decoration: liquidListCardDecoration(context),
                        sliver: SliverFixedExtentList.builder(
                          itemExtent: ContactRow.height,
                          itemCount: list.length,
                          itemBuilder: (context, i) => _buildContactRow(
                            context,
                            list,
                            i,
                            clipRadius: _cardClip(i, list.length),
                          ),
                        ),
                      ),
                    )
                  else
                    SliverFixedExtentList.builder(
                      itemExtent: ContactRow.height,
                      itemCount: list.length,
                      itemBuilder: (context, i) => _buildContactRow(context, list, i),
                    ),
                ],
              ],
              SliverToBoxAdapter(child: SizedBox(height: navBarClearance(context) + 8)),
            ],
          ),
        ),
        // Over the list, so a pull past the top leaves it put.
        ValueListenableBuilder(
          valueListenable: _selectionChanged,
          builder: (context, _, _) => ShiftingTitle(
            collapse: _collapse,
            text: selecting ? _selectionTitle(context) : context.l10n.navContacts,
            // Keyed on the mode only, so the count updates in place.
            switchKey: ValueKey(selecting),
            hidden: selecting,
          ),
        ),
        if (_sections.length > 1)
          Positioned(
            right: 4,
            top: top + headerBarHeight(context) + _titleHeight,
            bottom: navBarClearance(context),
            width: 140,
            child: FastScroller(
              letters: [for (final (l, _) in _sections) l],
              current: _currentLetter,
              onLetter: (l) => _scroll.jumpTo(_offsets[l]!.clamp(0, _scroll.position.maxScrollExtent)),
            ),
          ),
      ],
    );
  }
}

/// The Contacts header's controls, morphing like the Calls header's (no glass fades, which
/// flickered): glass search and menu; while selecting, search slides under the menu, the menu
/// grows into Select all / Deselect all, and Cancel slides in from the left (ColorOS).
class _Header extends StatelessWidget {
  const _Header({
    required this.selecting,
    required this.allSelected,
    required this.onToggleSelectAll,
    required this.onCancel,
    required this.menuKey,
    required this.searchKey,
    required this.onMenu,
  });

  final bool selecting;
  final bool allSelected;
  final VoidCallback onToggleSelectAll;
  final VoidCallback onCancel;
  final GlobalKey menuKey;
  final GlobalKey searchKey;
  final VoidCallback onMenu;

  static const double _button = 48;
  static const double _gap = 8;
  static const double _edge = 16;

  /// The Calls header's morph spring.
  static final _spring = GlassSpringCurve(
    SpringDescription.withDampingRatio(mass: 1, stiffness: 240, ratio: .78),
    const Duration(milliseconds: 550),
  );

  static double _out(double t) => (1 - t * 2).clamp(0.0, 1.0);
  static double _in(double t) => (t * 2 - 1).clamp(0.0, 1.0);

  static Widget _icon(BuildContext context, IconData icon, String tooltip, VoidCallback onTap) => IconButton(
    tooltip: tooltip,
    onPressed: onTap,
    style: IconButton.styleFrom(
      foregroundColor: context.palette.textPrimary,
      fixedSize: const Size.square(_button),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    icon: Icon(icon, size: 26),
  );

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final cancelWidth = SelectionPillLabel.widthFor(context, context.l10n.cancel);
    final selectAll = allSelected ? context.l10n.deselectAll : context.l10n.selectAll;
    return SizedBox(
      height: _button,
      child: LayoutBuilder(
        builder: (context, box) {
          final menuLeft = box.maxWidth - _edge - _button;
          final searchLeft = menuLeft - _gap - _button;
          return TweenAnimationBuilder<double>(
            tween: Tween(end: selecting ? 1 : 0),
            duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 550),
            curve: _spring,
            builder: (context, sel, _) => TweenAnimationBuilder<double>(
              tween: Tween(end: SelectionPillLabel.widthFor(context, selectAll)),
              duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 600),
              curve: FilterTabs.thumbSpring,
              builder: (context, labelWidth, _) => Stack(
                clipBehavior: Clip.none,
                children: [
                  // Search slides under the menu; its icon fades, its glass stays solid.
                  Positioned(
                    left: lerpDouble(searchLeft, menuLeft, sel),
                    child: IgnorePointer(
                      ignoring: selecting,
                      child: SearchMorphSource(
                        key: searchKey,
                        child: CallGlass(
                          child: Opacity(
                            opacity: (1 - sel * 1.5).clamp(0.0, 1.0),
                            child: _icon(
                              context,
                              Icons.search_rounded,
                              context.l10n.search,
                              () => openSearch(context, searchKey: searchKey),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Menu, growing leftwards into Select all / Deselect all.
                  Positioned(
                    right: _edge,
                    width: lerpDouble(_button, labelWidth, sel)!.clamp(_button - 6, labelWidth + 6),
                    height: _button,
                    // The menu measures this wrapper, outside the glass press, so holding the
                    // button doesn't shift where the menu opens.
                    child: KeyedSubtree(
                      key: menuKey,
                      child: CallGlass(
                        radius: _button / 2,
                        // Clipped only mid-morph.
                        child: ClipRSuperellipse(
                          borderRadius: const BorderRadius.all(Radius.circular(_button / 2)),
                          clipBehavior: sel == 0 || sel == 1 ? Clip.none : Clip.antiAlias,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              IgnorePointer(
                                ignoring: selecting,
                                child: Opacity(
                                  opacity: _out(sel),
                                  child: _icon(context, Icons.more_vert_rounded, context.l10n.moreOptions, onMenu),
                                ),
                              ),
                              IgnorePointer(
                                ignoring: !selecting,
                                child: Opacity(
                                  opacity: _in(sel),
                                  child: OverflowBox(
                                    minWidth: labelWidth,
                                    maxWidth: labelWidth,
                                    child: SelectionPillLabel(text: selectAll, onTap: onToggleSelectAll),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Cancel slides in from beyond the left edge (moved by layout, not a transform).
                  if (sel > 0)
                    Positioned(
                      left: lerpDouble(-cancelWidth - _edge, _edge, sel),
                      width: cancelWidth,
                      height: _button,
                      child: IgnorePointer(
                        ignoring: !selecting,
                        child: CallGlass(
                          radius: _button / 2,
                          child: SelectionPillLabel(text: context.l10n.cancel, onTap: onCancel),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Horizontal Liquid Glass strip for favourite contacts above the A–Z list.
class _FavoritesStrip extends StatelessWidget {
  const _FavoritesStrip({required this.favourites, required this.onTap, required this.onLongPress});

  static const double height = 102;

  final List<DialerContact> favourites;
  final ValueChanged<DialerContact> onTap;
  final ValueChanged<DialerContact> onLongPress;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        itemCount: favourites.length,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (context, i) {
          final c = favourites[i];
          return SizedBox(
            width: 82,
            child: CallGlass(
              radius: 22,
              blur: false,
              child: InkWell(
                borderRadius: BorderRadius.circular(22),
                onTap: () => onTap(c),
                onLongPress: () => onLongPress(c),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      ContactAvatar(id: c.id, name: c.name, size: 40),
                      const SizedBox(height: 6),
                      Text(
                        c.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: context.palette.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
