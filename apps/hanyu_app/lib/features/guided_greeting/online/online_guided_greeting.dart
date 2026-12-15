import '../../../core/network/learner_api.dart';
import '../../extended_learning/online/online_study_word.dart';
import '../../roleplay/online/online_roleplay.dart';
import '../data/greeting_store.dart';
import '../presentation/guided_greeting_config.dart';

const _greetingScenario = 'greetings';

GuidedGreetingConfig onlineGuidedGreeting(
  LearnerApi api, {
  required String account,
  required bool soundEnabled,
  void Function()? onWordSaved,
}) => GuidedGreetingConfig(
  store: GreetingStore(account: account),
  saveWord: (word) async {
    await saveOnlineStudyWord(
      api,
      account: account,
      scope: 'guided-hsk1',
      hanzi: word.hanzi,
      pinyin: word.pinyin,
      meaning: word.meaning,
    );
    onWordSaved?.call();
  },
  startConversation: (intent) async {
    final scenarios = await api.get('/v1/roleplay/scenarios');
    if (!jsonRows(scenarios).any((row) => row['id'] == _greetingScenario)) {
      return null;
    }
    final response = await api.write('/v1/roleplay/sessions', intent, {
      'scenario_id': _greetingScenario,
      'hsk_level': 1,
    });
    return response['id'] as String;
  },
  openConversation: (context, id) => openGuidedGreetingConversation(
    context,
    api,
    id,
    soundEnabled: soundEnabled,
  ),
);
