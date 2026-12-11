from datetime import date as Date, datetime
from typing import Literal

from pydantic import BaseModel, ConfigDict, Field
from pydantic.alias_generators import to_camel

Lang = Literal['en', 'hi', 'kn']


class CM(BaseModel):
    model_config = ConfigDict(alias_generator=to_camel, populate_by_name=True, extra='forbid', str_strip_whitespace=True)


class RegisterProfile(CM):
    date_of_birth: Date
    display_name: str = Field(min_length=1, max_length=80)
    locale: Lang = 'en'
    timezone: str = 'Asia/Kolkata'
    gender: str | None = Field(None, max_length=30)


class UserPatch(CM):
    display_name: str | None = Field(None, min_length=1, max_length=80)
    locale: Lang | None = None
    timezone: str | None = None
    photo_url: str | None = Field(None, max_length=500)


class DeviceIn(CM):
    device_id: str = Field(min_length=1, max_length=200)
    fcm_token: str = Field(min_length=1, max_length=500)
    platform: Literal['android', 'web']
    app_version: str | None = Field(None, max_length=30)


class Preferences(CM):
    content_types: list[Literal['video', 'audio', 'book', 'exercise']] = Field(default_factory=list, max_length=10)
    languages: list[Lang] = Field(default_factory=lambda: ['en'], max_length=3)
    chat_language: Literal['auto', 'en', 'hi', 'kn'] = 'auto'
    reminder_time: str = Field('21:00', pattern=r'^\d{2}:\d{2}$')
    notifications_enabled: bool = True


class ActivityGoals(CM):
    daily_steps: int = Field(6000, ge=1000, le=40000)
    sleep_hours: float = Field(7.5, ge=4, le=12)


GOALS = Literal['reduce_stress', 'sleep_better', 'focus', 'mindfulness', 'stay_active']


class WellbeingCheckin(CM):
    mood_lately: str | None = Field(None, max_length=60)
    happy_frequency: str | None = Field(None, max_length=40)
    energy_level: str | None = Field(None, max_length=40)
    relax_ability: str | None = Field(None, max_length=60)
    sleep_quality: str | None = Field(None, max_length=60)
    wellbeing_affectors: list[str] = Field(default_factory=list, max_length=12)
    coping_response: str | None = Field(None, max_length=60)
    social_connection: str | None = Field(None, max_length=60)
    support_need: str | None = Field(None, max_length=60)
    feel_better_activities: list[str] = Field(default_factory=list, max_length=12)


class Onboarding(CM):
    goals: list[GOALS] = Field(max_length=5)
    preferences: Preferences
    activity_goals: ActivityGoals = ActivityGoals()
    course: str | None = Field(None, max_length=80)
    year_of_study: int | None = Field(None, ge=1, le=10)
    residence: Literal['hostel', 'home', 'other'] | None = None
    wellbeing: WellbeingCheckin | None = None


class ProfilePatch(CM):
    course: str | None = Field(None, max_length=80)
    year_of_study: int | None = Field(None, ge=1, le=10)
    residence: Literal['hostel', 'home', 'other'] | None = None
    gender: str | None = Field(None, max_length=30)
    goals: list[GOALS] | None = None
    preferences: Preferences | None = None


class ConsentUpdate(CM):
    scopes: dict[str, bool]


class ParentConsentUpdate(CM):
    parent_progress: bool | None = None
    parent_crisis_alerts: bool | None = None


class GuardianInvite(CM):
    relation: Literal['mother', 'father', 'guardian', 'other']
    phone: str | None = Field(None, pattern=r'^\+?\d{10,15}$')
    email: str | None = Field(None, max_length=200)


class ParentRegister(CM):
    invite_code: str = Field(min_length=6, max_length=20)
    preferred_language: Lang = 'en'


class ParentPatch(CM):
    preferred_language: Lang | None = None
    notification_prefs: dict[str, bool] | None = None


class GuardianConsentUpdate(CM):
    status: Literal['granted', 'withdrawn']
    purposes: dict[str, bool] | None = None


class SubmitAssessment(CM):
    instrument_id: str = Field(max_length=60)
    context: Literal['onboarding', 'periodic', 'self_initiated'] = 'periodic'
    answers: dict[str, int]
    language: Lang | None = None


class MoodIn(CM):
    date: Date | None = None
    mood: int = Field(ge=1, le=5)
    energy: int | None = Field(None, ge=1, le=5)
    stress: int | None = Field(None, ge=1, le=5)
    tags: list[str] = Field(default_factory=list, max_length=10)
    note: str | None = Field(None, max_length=500)


class MoodPatch(CM):
    mood: int | None = Field(None, ge=1, le=5)
    energy: int | None = Field(None, ge=1, le=5)
    stress: int | None = Field(None, ge=1, le=5)
    tags: list[str] | None = Field(None, max_length=10)
    note: str | None = Field(None, max_length=500)


class RecPatch(CM):
    status: Literal['viewed', 'completed', 'dismissed', 'bookmarked']


class RecHealthMetrics(CM):
    period_days: int = Field(7, ge=1, le=7)
    days_with_data: int = Field(ge=1, le=7)
    avg_steps: int | None = Field(None, ge=0, le=200000)
    avg_active_calories: float | None = Field(None, ge=0, le=10000)
    avg_total_calories: float | None = Field(None, ge=0, le=20000)
    avg_distance_meters: int | None = Field(None, ge=0, le=500000)
    avg_workout_minutes: int | None = Field(None, ge=0, le=1440)
    avg_sleep_minutes: float | None = Field(None, ge=0, le=1440)


class RecRefresh(CM):
    query: str | None = Field(None, max_length=120)
    health_metrics: RecHealthMetrics | None = None


class RecVoiceSearch(CM):
    text: str = Field(min_length=1, max_length=500)
    health_metrics: RecHealthMetrics | None = None


class ChatMsg(CM):
    text: str = Field(min_length=1, max_length=500)


class Feedback(CM):
    helpful: bool
    session_id: str
    reason: Literal['irrelevant', 'unclear', 'unsafe'] | None = None


class GameSessionIn(CM):
    game_type: Literal['calm_balance', 'steady_breath', 'focus_garden']
    started_at: datetime
    ended_at: datetime
    completed: bool = True
    metrics: dict[str, float | int | str]
    client_version: str | None = Field(None, max_length=30)


class DailyIn(CM):
    steps: int | None = Field(None, ge=0, le=200000)
    active_minutes: int | None = Field(None, ge=0, le=1440)
    distance_meters: int | None = Field(None, ge=0, le=500000)
    sleep_total_minutes: int | None = Field(None, ge=0, le=1440)
    sleep_start_at: datetime | None = None
    sleep_end_at: datetime | None = None
    sleep_stages: dict[str, int] | None = None
    source: Literal['health_connect', 'phone_sensor', 'manual'] = 'health_connect'


class DailyBatchItem(DailyIn):
    date: Date


class DailyBatch(CM):
    days: list[DailyBatchItem] = Field(max_length=30)


class Goals(CM):
    daily_steps: int = Field(ge=1000, le=40000)
    sleep_hours: float = Field(ge=4, le=12)


class CounsellingRequestIn(CM):
    reason_category: Literal['academic_stress', 'sleep', 'anxiety', 'relationships', 'other']
    note: str | None = Field(None, max_length=500)
    urgency: Literal['routine', 'soon', 'urgent'] = 'routine'
    preferred_mode: Literal['video', 'chat', 'in_person'] = 'video'
    preferred_language: Lang | None = None
    preferred_windows: list[dict[str, str]] = Field(default_factory=list, max_length=7)
    source: Literal['student', 'crisis_alert', 'chatbot_prompt'] = 'student'


class CancelIn(CM):
    status: Literal['cancelled'] | None = None
    reason: str | None = Field(None, max_length=300)


class ReasonIn(CM):
    reason: str | None = Field(None, max_length=300)


class Window(CM):
    model_config = ConfigDict(alias_generator=to_camel, populate_by_name=True, extra='forbid')
    from_: str = Field(alias='from', pattern=r'^\d{2}:\d{2}$')
    to: str = Field(pattern=r'^\d{2}:\d{2}$')


class AvailabilityIn(CM):
    timezone: str = 'Asia/Kolkata'
    slot_minutes: int = Field(45, ge=15, le=120)
    buffer_minutes: int = Field(15, ge=0, le=60)
    weekly: dict[Literal['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'], list[Window]]
    exceptions: list[dict[str, str | bool]] = Field(default_factory=list, max_length=90)


class AppointmentIn(CM):
    student_id: str
    request_id: str | None = None
    start_at: datetime
    mode: Literal['video', 'chat', 'in_person'] = 'video'
    location: str | None = Field(None, max_length=200)


class AppointmentPatch(CM):
    start_at: datetime | None = None
    status: Literal['completed', 'no_show', 'cancelled'] | None = None
    cancel_reason: str | None = Field(None, max_length=300)


class NoteIn(CM):
    content: str = Field(min_length=1, max_length=5000)
    appointment_id: str | None = None
    tags: list[str] = Field(default_factory=list, max_length=10)


class NotePatch(CM):
    content: str | None = Field(None, min_length=1, max_length=5000)
    tags: list[str] | None = Field(None, max_length=10)


class FollowUpIn(CM):
    student_id: str
    task: str = Field(min_length=1, max_length=300)
    due_date: Date
    appointment_id: str | None = None


class FollowUpPatch(CM):
    status: Literal['open', 'done', 'cancelled'] | None = None
    task: str | None = Field(None, max_length=300)
    due_date: Date | None = None


class ResolveIn(CM):
    resolution_note: str | None = Field(None, max_length=500)
    false_positive: bool = False


class RoomIn(CM):
    appointment_id: str


class NotifSettings(CM):
    enabled: bool = True
    reminder_time: str | None = Field(None, pattern=r'^\d{2}:\d{2}$')
    categories: dict[str, bool] = Field(default_factory=dict)
