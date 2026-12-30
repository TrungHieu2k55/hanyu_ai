import os

from app.infrastructure.health import HealthProbe, ready
from app.core.ports import Access, Call, Identity, Result, UnconfiguredBackend
from app.features.accounts.accounts import Accounts, policies_from_env
from app.features.accounts.avatar import AvatarService
from app.features.accounts.deletions import Deletions
from app.features.accounts.feedback import Feedback
from app.features.admin.admin_content import AdminContent
from app.features.admin.admin_delete import AdminDelete
from app.features.admin.admin_import import AdminImport
from app.features.admin.admin_path_lessons import AdminPathLessons
from app.features.admin.admin_study_lessons import AdminStudyLessons
from app.features.admin.admin_packages import AdminPackages
from app.features.exams.hsk_papers import HskPapers
from app.features.exams.exams import Exams
from app.features.jobs.service import JobService
from app.features.media.learning_images import LearningImages
from app.features.media.service import MediaService
from app.features.ocr.ocr_backend import OcrService
from app.features.ocr.ocr_providers import pinned_models_from_env
from app.features.review.progress import Progress
from app.features.review.reviews import Reviews
from app.features.roleplay.conversation_jobs import ConversationJobs, conversation_models
from app.features.roleplay.conversation_providers import GeminiConversation
from app.features.roleplay.roleplay import Roleplay
from app.features.speech.tts import SpeechProvider, Tts, speech_from_env
from app.features.study.study_curriculum import StudyCurriculum
from app.features.study.study_tools import StudyTools
from app.features.vocabulary.vocabulary import Vocabulary
from app.features.vocabulary.vocabulary_path import VocabularyPath
from app.features.vocabulary.practice_sync import PracticeSync
from app.features.vocabulary.vocabulary_coach import VocabularyCoach
from app.features.vocabulary.learning_plan import LearningPlan
from app.features.vocabulary.today import StudyToday
from app.features.admin.learning_report import LearningReport
from app.features.roleplay.openrouter import fallback_from_env
from app.features.writing.cnn import HandwritingCnn, Model, model_from_env
from app.features.writing.writing import Writing
from app.infrastructure.postgres import Database
from app.infrastructure.storage import ImageStorage, LEARNING_BUCKET, LEARNING_IMAGE_BUCKET, SupabaseImageStorage


class PostgresBackend(UnconfiguredBackend):
    def __init__(
        self,
        db: Database,
        storage: ImageStorage,
        models: dict[str, str] | None = None,
        *,
        policies: dict | None = None,
        learning_storage: ImageStorage | None = None,
        illustration_storage: ImageStorage | None = None,
        cnn_model: Model | None = None,
        speech_provider: SpeechProvider | None = None,
        deletion_enabled: bool = False,
        study_transcriber: GeminiConversation | None = None,
        live_conversation_models: dict | None = None,
        coach_fallback=None,
    ):
        self.db = db
        self.accounts = Accounts(db, policies)
        self.vocabulary = Vocabulary(db, self.accounts)
        self.vocabulary_path = VocabularyPath(db, self.accounts)
        self.practice_sync = PracticeSync(db, self.accounts)
        self.learning_plan = LearningPlan(db,self.accounts)
        self.study_today = StudyToday(db, self.accounts)
        self.learning_report = LearningReport(db, self.accounts)
        self.vocabulary_coach = VocabularyCoach(db,self.accounts,study_transcriber,(live_conversation_models or {}).get("turn"),coach_fallback)
        self.reviews = Reviews(db, self.accounts, self.vocabulary)
        self.progress = Progress(db, self.accounts)
        self.hsk_papers = HskPapers(db, self.accounts)
        self.exams = Exams(db, self.accounts)
        self.feedback = Feedback(db, self.accounts)
        self.admin = AdminContent(db, self.accounts)
        self.learning_storage = learning_storage
        self.illustrations = LearningImages(db, self.accounts, illustration_storage)
        self.admin_import = AdminImport(db, self.accounts, learning_storage)
        self.admin_path_lessons = AdminPathLessons(db, self.accounts)
        self.admin_study_lessons = AdminStudyLessons(db, self.accounts)
        self.admin_delete = AdminDelete(db, self.accounts)
        self.admin_packages = AdminPackages(db,self.accounts)
        self.cnn = HandwritingCnn(db, self.accounts, cnn_model)
        self.writing = Writing(db, self.accounts, learning_storage, self.cnn)
        self.roleplay = Roleplay(db, self.accounts, live_conversation_models)
        self.conversation = ConversationJobs(
            db, self.accounts, self.roleplay, storage, live_conversation_models
        )
        self.deletions = Deletions(db, self.accounts, deletion_enabled)
        self.tts = Tts(db, self.accounts, learning_storage, speech_provider)
        self.study = StudyCurriculum(
            db,
            self.accounts,
            self.tts,
            study_transcriber,
            (live_conversation_models or {}).get("transcription"),
        )
        self.study_tools = StudyTools(db, self.accounts)
        self.jobs = JobService(db, self.accounts)
        self.avatars = AvatarService(db, self.accounts, storage)
        self.media = MediaService(db, self.accounts, storage, learning_storage)
        self.ocr = OcrService(db, self.accounts, storage, models or {})
        live = live_conversation_models or {}
        self.health = HealthProbe(db, self.cnn, {
            "policies": bool(policies),
            "ocr": bool(models),
            "learning_storage": bool(learning_storage),
            "cnn": bool(cnn_model),
            "tts": bool(speech_provider),
            "account_deletion": deletion_enabled,
            "transcription": bool(live.get("transcription")),
            "roleplay": bool(live.get("turn")),
            "reply_audio": bool(live.get("turn_audio")),
        })
        self.ready = all(self.health.settings.values())
        self._handlers = self._operation_handlers()

    async def healthy(self) -> bool:
        return ready(await self.health.checks())

    async def access(self, identity: Identity) -> Access:
        return await self.accounts.access(identity)

    async def deletion_status(self, token: str) -> Result:
        return await self.deletions.status(token)

    def _operation_handlers(self):
        return {
            "listVocabularyPath": self.vocabulary_path.list_lessons,
            "getVocabularyOfflinePack": self.vocabulary_path.offline_pack,
            "listPracticeState": self.practice_sync.list,
            "getPracticeState": self.practice_sync.get,
            "putPracticeState": self.practice_sync.put,
            "vocabularyCoach": self.vocabulary_coach.run,
            "reviewHskExam": self.vocabulary_coach.run,
            "getVocabularyPlacement": self.learning_plan.placement,
            "gradeVocabularyPlacement": self.learning_plan.grade,
            "getVocabularyPlan": self.learning_plan.goals,
            "getStudyToday": self.study_today.get,
            "setVocabularyPlan": self.learning_plan.set_goal,
            "adminCoachDraft": self.vocabulary_coach.run,
            "getVocabularyPathLesson": self.vocabulary_path.get_lesson,
            "getWordRecall": self.vocabulary_path.recall,
            "saveWordRecall": self.vocabulary_path.save_recall,
            "saveVocabularyPathDraft": self.vocabulary_path.save_draft,
            "submitVocabularyPath": self.vocabulary_path.submit,
            "listStudyLessons": self.study.list_lessons,
            "getStudyLesson": self.study.get_lesson,
            "submitStudyAttempt": self.study.submit,
            "studyLessonAudio": self.study.audio,
            "transcribeStudySpeech": self.study.transcribe,
            "transcribeVocabularySpeech": self.study.transcribe,
            "getStudyOfflinePack": self.study.offline_pack,
            "listStudyDecks": self.study_tools.list_decks,
            "getStudyDeck": self.study_tools.get_deck,
            "putStudyDeck": self.study_tools.put_deck,
            "deleteStudyDeck": self.study_tools.delete_deck,
            "putStudyDeckItem": self.study_tools.put_deck_item,
            "deleteStudyDeckItem": self.study_tools.delete_deck_item,
            "searchStudyDictionary": self.vocabulary.dictionary,
            "listStudyLookups": self.study_tools.lookup_history,
            "recordStudyLookup": self.study_tools.record_lookup,
            "clearStudyLookups": self.study_tools.clear_lookups,
            "listStudyMistakes": self.study_tools.mistakes,
            "getStudyGoals": self.study_tools.goals,
            "getStudyReminder": self.study_tools.get_reminder,
            "putStudyReminder": self.study_tools.put_reminder,
            "listVocabulary": self.vocabulary.words,
            "getVocabulary": self.vocabulary.word,
            "listLearningItems": self.vocabulary.items,
            "getLearningItem": self.vocabulary.item,
            "saveLearningItem": self.vocabulary.save,
            "changeItemState": self.vocabulary.state,
            "listNotes": self.vocabulary.notes,
            "createNote": self.vocabulary.create_note,
            "editNote": self.vocabulary.edit_note,
            "deleteNote": self.vocabulary.delete_note,
            "selectDefaultNote": self.vocabulary.default_note,
            "reviewQueue": self.vocabulary.queue,
            "startReview": self.reviews.start,
            "getReview": self.reviews.get,
            "changeReviewState": self.reviews.state,
            "revealCard": self.reviews.reveal,
            "rateCard": self.reviews.rate,
            **{op: self.hsk_papers.run for op in (
                "adminHskList", "adminHskRead", "adminHskCreate", "adminHskStatus",
                "hskList", "hskStart", "hskSubmit", "hskProgress", "hskSave",
            )},
            "listTests": self.exams.tests,
            "startTest": self.exams.start,
            "listAttempts": self.exams.attempts,
            "getAttempt": self.exams.get,
            "saveAnswer": self.exams.answer,
            "submitTest": self.exams.submit,
            "getTestResult": self.exams.result,
            "getDashboard": self.progress.dashboard,
            "listActivities": self.progress.activities,
            "updateMe": self.accounts.update,
            "updateAvatar": self.avatars.update_avatar,
            "requestDeletion": self.deletions.request,
            "resolveSample": self.vocabulary.resolve_sample,
            "editPersonalEntry": self.vocabulary.edit_personal,
            "linkPersonalEntry": self.vocabulary.link_personal,
            "deleteScan": self.ocr.delete_scan,
            "deletePrivateMedia": self.media.delete_media,
            "createFeedback": self.feedback.create,
            "listOwnFeedback": self.feedback.list,
            "getOwnFeedback": self.feedback.get,
            "adminListReports": self.feedback.list,
            "adminGetReport": self.feedback.get,
            "adminUpdateReport": self.feedback.update,
            "uploadLearningMedia": self.admin_import.upload,
            "startImport": self.admin_import.start,
            "adminListPathLessons": self.admin_path_lessons.list,
            "adminDeleteContent": self.admin_delete.delete,
            "adminListStudyLessons": self.admin_study_lessons.list,
            "adminCreateStudyLessons": self.admin_study_lessons.create_many,
            "adminGetStudyLesson": self.admin_study_lessons.get,
            "adminSaveStudyLesson": self.admin_study_lessons.save,
            "adminTransitionStudyLesson": self.admin_study_lessons.transition,
            "adminListContentPackages": self.admin_packages.list,
            "adminGetContentPackage": self.admin_packages.get,
            "adminSearchPathWords": self.admin_path_lessons.search_words,
            "stageContentPackage": self.admin_packages.stage,
            "commitContentPackage": self.admin_packages.commit,
            "adminGetPathLesson": self.admin_path_lessons.get,
            "adminSavePathLesson": self.admin_path_lessons.save,
            "adminTransitionPathLesson": self.admin_path_lessons.transition,
            "getImport": self.admin_import.get,
            "listMyImports": self.admin_import.recent,
            "getImportSource": self.admin_import.source,
            "mapImport": self.admin_import.map,
            "validateImport": self.admin_import.validate,
            "getImportRows": self.admin_import.rows,
            "confirmImport": self.admin_import.confirm,
            "adminOverview": self.admin.overview,
            "adminLearningReport": self.learning_report.get,
            "adminArchiveContent": self.admin.archive,
            "adminListContentRevisions": self.admin.list_revisions,
            "adminGetContentRevision": self.admin.get_revision,
            "adminListWords": self.admin.words,
            "adminGetWord": self.admin.get_word,
            "adminCreateWord": self.admin.revise_word,
            "adminReviseWord": self.admin.revise_word,
            "adminListTests": self.admin.tests,
            "adminGetTest": self.admin.get_test,
            "adminCreateTest": self.admin.revise_test,
            "adminReviseTest": self.admin.revise_test,
            "adminListQuestions": self.admin.questions,
            "adminGetQuestion": self.admin.get_question,
            "transitionContent": self.admin.transition,
            "adminBulkTransitionContent": self.admin_packages.bulk_transition,
            "listScenarios": self.admin.scenarios,
            "startRoleplay": self.roleplay.start,
            "listRoleplay": self.roleplay.list,
            "getRoleplay": self.roleplay.get,
            "deleteRoleplay": self.roleplay.end_or_delete,
            "endRoleplay": self.roleplay.end_or_delete,
            "createTextDraft": self.roleplay.write_draft,
            "confirmDraft": self.roleplay.write_draft,
            "getDraft": self.roleplay.draft,
            "transcribeAudio": self.conversation.create,
            "submitTurn": self.conversation.create,
            "retryTurnAudio": self.conversation.create,
            "getScenario": self.admin.scenarios,
            "adminListScenarios": self.admin.scenarios,
            "adminGetScenario": self.admin.scenarios,
            "adminCreateScenario": self.admin.revise_scenario,
            "adminReviseScenario": self.admin.revise_scenario,
            "listCharacters": self.writing.characters,
            "strokeData": self.writing.strokes,
            "saveQuiz": self.writing.quiz,
            "predictCharacter": self.cnn.predict,
            "confirmCharacter": self.cnn.confirm,
            "ttsContent": self.tts.content,
            "getMe": self.accounts.get_me,
            "currentPolicies": self.accounts.policies,
            "bootstrapMe": self.accounts.bootstrap,
            "getConsents": self.accounts.list_consents,
            "recordConsent": self.accounts.record_consent,
            "createOcrJob": self.ocr.create,
            "listScans": self.ocr.list_scans,
            "getScan": self.ocr.get_scan,
            "editScan": self.ocr.edit_scan,
            "listScanTokens": self.ocr.list_scan_tokens,
            "listJobs": self.jobs.list_jobs,
            "getJob": self.jobs.get_job,
            "cancelJob": self.jobs.cancel,
            "getMediaUrl": self.media.sign_media,
            "uploadLearningImage": self.illustrations.upload,
            "adminPreviewLearningImage": self.illustrations.admin_preview,
            "getLearningImage": self.illustrations.learner_link,
            "getOfflineLearningImage": self.illustrations.learner_offline,
            "adminPreviewExamAudio": self.media.preview_exam_audio,
        }

    async def execute(self, call: Call) -> Result:
        handler = self._handlers.get(call.operation)
        if handler is None:
            return await super().execute(call)
        return await handler(call)


def postgres_backend_from_env() -> PostgresBackend | UnconfiguredBackend:
    dsn = os.getenv("HANYU_DATABASE_URL", "").strip()
    if not dsn:
        return UnconfiguredBackend()
    url, storage, key, terms = [
        os.getenv(name, "").strip()
        for name in (
            "SUPABASE_URL",
            "SUPABASE_STORAGE_KEY",
            "HANYU_SIGNING_KEY",
            "HANYU_TERMS_VERSION",
        )
    ]
    if not (url and storage and len(key.encode()) >= 32 and terms):
        raise ValueError(
            "PostgreSQL backend requires the Supabase URL, Storage key, a signing key of at least 32 bytes and current terms version"
        )
    gemini_key = os.getenv("GEMINI_API_KEY", "").strip()
    return PostgresBackend(
        Database(dsn, key.encode(), terms),
        SupabaseImageStorage(url, storage),
        pinned_models_from_env(),
        policies=policies_from_env(terms),
        learning_storage=SupabaseImageStorage(url, storage, bucket=LEARNING_BUCKET),
        illustration_storage=SupabaseImageStorage(url, storage, bucket=LEARNING_IMAGE_BUCKET),
        cnn_model=model_from_env(),
        speech_provider=speech_from_env(),
        deletion_enabled=os.getenv("HANYU_DELETION_ENABLED") == "1",
        live_conversation_models=conversation_models(),
        study_transcriber=GeminiConversation(gemini_key) if gemini_key else None,
        coach_fallback=fallback_from_env(),
    )
