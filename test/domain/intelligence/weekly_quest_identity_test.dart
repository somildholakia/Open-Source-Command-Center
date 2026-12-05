import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/domain/domain.dart';

const _timezone = String.fromEnvironment('OSCC_QUEST_DST_REGRESSION');

void main() {
  final quest = QuestCatalog.all.singleWhere(
    (definition) => definition.id == 'weekly_contributions',
  );

  test('weekly identity shares the civil Monday used by the quest window', () {
    final lateSunday = DateTime(2026, 11, 1, 23, 30);
    expect(
      quest.periodKey(lateSunday),
      'weekly_contributions@weekly:2026-10-26',
    );
    expect(quest.periodEndsAt(lateSunday), DateTime(2026, 11, 2));
    expect(
      quest.periodKey(DateTime(2026, 11, 2)),
      'weekly_contributions@weekly:2026-11-02',
    );
  });

  if (_timezone == 'new_york') {
    test('real autumn clock change used to assign Tuesday to late Sunday', () {
      final lateSunday = DateTime(2026, 11, 1, 23, 30);
      final oldAnchor = lateSunday.subtract(
        Duration(days: lateSunday.weekday - 1),
      );
      expect(lateSunday.timeZoneOffset, const Duration(hours: -5));
      expect(oldAnchor.timeZoneOffset, const Duration(hours: -4));
      expect(contributionDateKey(oldAnchor), '2026-10-27');
      expect(
        quest.periodKey(lateSunday.toUtc()),
        'weekly_contributions@weekly:2026-10-26',
      );
    });
  }

  if (_timezone == 'cairo') {
    test('real spring clock change used to assign the preceding Sunday', () {
      final saturday = DateTime(2026, 4, 25, 0, 30);
      final oldAnchor = saturday.subtract(Duration(days: saturday.weekday - 1));
      expect(saturday.timeZoneOffset, const Duration(hours: 3));
      expect(oldAnchor.timeZoneOffset, const Duration(hours: 2));
      expect(contributionDateKey(oldAnchor), '2026-04-19');
      expect(
        quest.periodKey(saturday.toUtc()),
        'weekly_contributions@weekly:2026-04-20',
      );
    });
  }

  test('only valid catalog weekly aliases coalesce; distinct raw history stays intact', () {
    const raw = {
      'weekly_contributions@weekly:2026-04-13',
      'weekly_contributions@weekly:2026-04-19',
      'weekly_contributions@weekly:2026-04-20',
      'weekly_contributions@weekly:2026-04-21',
      'weekly_contributions@weekly:2026-04-27',
      'weekly_issues@weekly:2026-04-21',
      'daily_commit@daily:2026-04-19',
      'retired_quest@weekly:2026-04-21',
      'weekly_contributions@weekly:2026-02-30',
      'weekly_issues@weekly:2026-04-23',
    };
    const record = ProgressionRecord(completedQuestKeys: raw);
    expect(record.completedQuestCount, 8);
    expect(record.distinctCompletionKeys, {
      'weekly_contributions@weekly:2026-04-13',
      'weekly_contributions@weekly:2026-04-20',
      'weekly_contributions@weekly:2026-04-27',
      'weekly_issues@weekly:2026-04-20',
      'daily_commit@daily:2026-04-19',
      'retired_quest@weekly:2026-04-21',
      'weekly_contributions@weekly:2026-02-30',
      'weekly_issues@weekly:2026-04-23',
    });
    expect(record.isQuestCompleted('weekly_issues@weekly:2026-04-20'), isTrue);
    expect(record.isQuestCompleted('weekly_issues@weekly:2026-04-13'), isFalse);
    expect(
      record.withQuestCompleted('weekly_issues@weekly:2026-04-20'),
      same(record),
    );
    expect(ProgressionRecord.decode(record.encode()).completedQuestKeys, raw);
  });

  test('the engine counts each logical weekly reward once, including an alias-only completion', () {
    const record = ProgressionRecord(
      completedQuestKeys: {
        'weekly_contributions@weekly:2026-10-19',
        'weekly_contributions@weekly:2026-10-26',
        'weekly_contributions@weekly:2026-10-27',
        'weekly_issues@weekly:2026-10-25',
      },
    );
    final intelligence = DeveloperIntelligenceEngine.compute(
      activities: const [],
      progression: record,
      now: DateTime(2026, 11, 1, 23, 30),
    );
    expect(intelligence.xp.questXp, 2 * quest.xpReward + 50);
    expect(intelligence.completedQuestCount, 3);
    expect(intelligence.newlyCompletedQuestKeys, isEmpty);
    expect(
      intelligence.quests
          .singleWhere((entry) => entry.id == 'weekly_issues')
          .isCompleted,
      isTrue,
    );
  });
}
