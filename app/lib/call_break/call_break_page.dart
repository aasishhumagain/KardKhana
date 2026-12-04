import 'package:material_ui/material_ui.dart';

import '../cards/playing_card.dart';
import '../lan/lan_room_setup_page.dart';
import '../ui/game_table_screen.dart';
import '../ui/table_actions.dart';
import '../ui/table_scene.dart';
import '../ui/table_widgets.dart';
import 'call_break_game.dart';
import 'call_break_room.dart';
import 'call_break_session.dart';
import 'offline_call_break.dart';

void openOfflineCallBreak(BuildContext context) {
  final session = OfflineCallBreak(animateDeals: true);
  Navigator.of(context).push<void>(
    MaterialPageRoute<void>(builder: (_) => _CallBreakTable(session: session)),
  );
}

class CallBreakSetupPage extends StatelessWidget {
  const CallBreakSetupPage({required this.host, super.key});

  final bool host;

  @override
  Widget build(BuildContext context) => LanRoomSetupPage<CallBreakRoom>(
    host: host,
    minPlayers: CallBreakGame.playerCount,
    maxPlayers: CallBreakGame.playerCount,
    createRoom: (name, _) => CallBreakRoom.host(name),
    joinRoom: CallBreakRoom.join,
    buildTable: (room, addresses) =>
        _CallBreakTable(session: room, addresses: addresses),
  );
}

class _CallBreakTable extends StatefulWidget {
  const _CallBreakTable({required this.session, this.addresses = const []});

  final CallBreakSession session;
  final List<String> addresses;

  @override
  State<_CallBreakTable> createState() => _CallBreakTableState();
}

class _CallBreakTableState extends State<_CallBreakTable> {
  @override
  void dispose() {
    widget.session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final room = session is CallBreakRoom ? session : null;
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final view = session.view;
        final phase = view['phase'] as String;
        final players = (view['players'] as List).cast<Map<String, dynamic>>();
        final seat = view['seat'] as int;
        final connected = room?.connected ?? true;
        final canAdvance = (room?.isHost ?? true) && connected;

        return GameTableScreen(
          title: room == null ? 'Call Break · Offline' : 'Call Break',
          view: view,
          roundLabel: 'Round',
          onDealFinished: session is OfflineCallBreak
              ? session.completeDeal
              : null,
          actions: phase == 'bidding' && seat == view['turn'] && connected
              ? TableActionBar(
                  scrollHorizontally: true,
                  actions: [
                    for (var bid = 1; bid <= CallBreakGame.cardsPerHand; bid++)
                      TableAction(
                        label: '$bid',
                        onPressed: () => session.send('bid', {'bid': bid}),
                      ),
                  ],
                )
              : canAdvance && (phase == 'roundEnd' || phase == 'matchEnd')
              ? TableActionBar(
                  actions: [
                    TableAction(
                      label: phase == 'roundEnd'
                          ? 'Deal next round'
                          : 'Rematch',
                      icon: Icons.refresh_rounded,
                      tone: TableActionTone.primary,
                      onPressed: () => session.send(
                        phase == 'roundEnd' ? 'next' : 'rematch',
                      ),
                    ),
                  ],
                )
              : null,
          table: connected && phase != 'lobby' && phase != 'ended'
              ? _buildMatch(
                  session,
                  view,
                  players,
                  seat,
                  phase,
                  notice: room?.notice,
                )
              : ListView(
                  padding: tablePadding,
                  children: [
                    if (room?.notice case final notice?)
                      _Message(text: notice, isError: true),
                    if (room != null && (!room.connected || phase == 'ended'))
                      _Message(
                        text:
                            view['ended'] as String? ??
                            'Return to the catalog to join a new room.',
                      )
                    else if (room != null && phase == 'lobby')
                      LanRoomLobby(room: room, addresses: widget.addresses),
                  ],
                ),
        );
      },
    );
  }

  Widget _buildMatch(
    CallBreakSession session,
    Map<String, dynamic> view,
    List<Map<String, dynamic>> players,
    int seat,
    String phase, {
    String? notice,
  }) {
    final round = view['round'] as int;
    final lastTrick = (view['lastTrick'] as List).cast<List<dynamic>>();
    final lastWinner = view['lastWinner'] as int?;
    final names = [
      for (var index = 0; index < players.length; index++)
        index == seat ? 'You' : players[index]['name'] as String,
    ];
    final progress = 'Round $round / ${CallBreakGame.roundsPerMatch}';
    if (phase == 'roundEnd' || phase == 'matchEnd') {
      final scores = players.map((player) => player['score'] as int).toList();
      final bestScore = scores.reduce((a, b) => a > b ? a : b);
      final winners = [
        for (var index = 0; index < players.length; index++)
          if (scores[index] == bestScore) index,
      ];
      final matchEnd = phase == 'matchEnd';
      final winnerText = switch (winners) {
        [final winner] when winner == seat => 'You win',
        [final winner] => '${names[winner]} wins',
        _ => 'Tie · ${winners.map((winner) => names[winner]).join(', ')}',
      };
      return _RoundScorecard(
        title: matchEnd ? 'Match complete' : 'Round $round complete',
        summary: matchEnd ? '$progress · $winnerText' : progress,
        lastTrick: lastWinner == null
            ? null
            : 'Last trick · ${names[lastWinner]} won · '
                  '${lastTrick.map((play) => cardLabel(play[1] as int)).join('  ')}',
        localSeat: seat,
        rows: [
          for (var i = 0; i < players.length; i++)
            [
              names[i],
              '${players[i]['bid'] ?? '–'}',
              '${players[i]['tricks']}',
              _points(players[i]['roundScore'] as int, signed: true),
              _points(scores[i]),
            ],
        ],
      );
    }

    final turn = view['turn'] as int;
    final bidding = phase == 'bidding';
    final hand = (view['hand'] as List).cast<int>();
    final legal = (view['legal'] as List).cast<int>();
    final trick = (view['trick'] as List).cast<List<dynamic>>();
    final status = switch ((bidding, turn == seat)) {
      (true, true) => 'Your bid',
      (true, false) => '${players[turn]['name']} is bidding',
      (false, true) => 'Your turn to play',
      (false, false) => '${players[turn]['name']} is playing',
    };

    final showingLast = trick.isEmpty && lastTrick.isNotEmpty;
    final plays = showingLast ? lastTrick : trick;
    return TableScene(
      seats: [
        for (var i = 0; i < players.length; i++)
          (
            name: names[i],
            detail: players[i]['bid'] == null
                ? 'Waiting to bid'
                : 'Bid ${players[i]['bid']} · Won ${players[i]['tricks']}',
          ),
      ],
      localSeat: seat,
      activeSeat: turn,
      status: status,
      progress: progress,
      notice: notice,
      round: round,
      cards: [
        for (final [int thrower, int card] in plays)
          (
            serial: card,
            seat: thrower,
            face: Semantics(
              label: '${names[thrower]} played',
              child: PlayingCard(card, compact: true),
            ),
          ),
      ],
      center: bidding
          ? const Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '♠',
                  style: TextStyle(
                    color: Color(0xFFFFDA96),
                    fontSize: 24,
                    height: 1,
                  ),
                ),
                Text('Spades are trump'),
              ],
            )
          : Align(
              alignment: plays.isEmpty ? Alignment.center : Alignment.topCenter,
              child: Text(
                showingLast && lastWinner != null
                    ? 'Last trick · ${names[lastWinner]} won'
                    : plays.isEmpty
                    ? 'Lead a card · ♠ Trump'
                    : 'Current trick · ♠ Trump',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFFFFD993),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
      hand: hand.isEmpty
          ? const SizedBox(height: 69)
          : HandSpread(
              cards: [
                for (final card in hand)
                  PlayingCard(
                    card,
                    key: ValueKey(card),
                    compact: true,
                    dimmed: !bidding && seat == turn && !legal.contains(card),
                    onPressed: legal.contains(card)
                        ? () => session.send('play', {'card': card})
                        : null,
                  ),
              ],
            ),
    );
  }
}

String _points(int tenths, {bool signed = false}) =>
    '${signed && tenths > 0 ? '+' : ''}${(tenths / 10).toStringAsFixed(1)}';

class _RoundScorecard extends StatelessWidget {
  const _RoundScorecard({
    required this.title,
    required this.summary,
    required this.lastTrick,
    required this.localSeat,
    required this.rows,
  });

  final String title;
  final String summary;
  final String? lastTrick;
  final int localSeat;
  final List<List<String>> rows;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final labelStyle = theme.textTheme.labelMedium?.copyWith(
      color: colors.onSurfaceVariant,
    );
    const headings = ['Player', 'Bid', 'Tricks', 'Round points', 'Total'];

    Widget cell(String value, int column, {bool heading = false}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Text(
        value,
        textAlign: column == 0 ? TextAlign.start : TextAlign.end,
        style: heading
            ? labelStyle
            : theme.textTheme.bodyMedium?.copyWith(
                fontWeight: column == 0 || column == 4
                    ? FontWeight.w700
                    : FontWeight.normal,
              ),
      ),
    );

    return Center(
      child: SingleChildScrollView(
        padding: tablePadding,
        child: SizedBox(
          width: 500,
          child: CardTray(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: colors.primary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(summary, textAlign: TextAlign.center, style: labelStyle),
                const SizedBox(height: 4),
                Table(
                  defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                  columnWidths: const {
                    0: FlexColumnWidth(2.1),
                    1: FlexColumnWidth(.65),
                    3: FlexColumnWidth(1.4),
                  },
                  border: TableBorder(
                    horizontalInside: BorderSide(color: colors.outlineVariant),
                  ),
                  children: [
                    TableRow(
                      children: [
                        for (var column = 0; column < headings.length; column++)
                          Semantics(
                            header: true,
                            child: cell(
                              headings[column],
                              column,
                              heading: true,
                            ),
                          ),
                      ],
                    ),
                    for (var row = 0; row < rows.length; row++)
                      TableRow(
                        decoration: row == localSeat
                            ? BoxDecoration(color: colors.surfaceContainer)
                            : null,
                        children: [
                          for (
                            var column = 0;
                            column < headings.length;
                            column++
                          )
                            cell(rows[row][column], column),
                        ],
                      ),
                  ],
                ),
                if (lastTrick case final trick?)
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Text(
                      trick,
                      textAlign: TextAlign.center,
                      style: labelStyle,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text, this.isError = false});

  final String text;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: isError ? theme.colorScheme.error : null,
        ),
      ),
    );
  }
}
