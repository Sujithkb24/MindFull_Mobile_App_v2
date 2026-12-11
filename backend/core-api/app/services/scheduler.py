import logging

from apscheduler.schedulers.asyncio import AsyncIOScheduler
from apscheduler.triggers.cron import CronTrigger

from .jobs import JOBS

log = logging.getLogger('mindfull.scheduler')
TZ = 'Asia/Kolkata'
SCHEDULE = {
    'daily-insights': dict(hour=2, minute=0), 'appointment-reminders': dict(minute='*/15'), 'nudges': dict(minute='*/15'),
    'expire-requests': dict(hour=3, minute=0), 'process-deletions': dict(hour=4, minute=0),
    'assignment-sweeper': dict(minute='*/5'), 'age-transition': dict(hour=1, minute=0),
    'parent-weekly-summary': dict(day_of_week='sun', hour=18, minute=0), 'index-health': dict(minute=0), 'due-tasks': dict(minute='*'), 'chat-episodes': dict(minute='*/15'),
}


def _wrap(name):
    async def run():
        try:
            await JOBS[name]()
        except Exception:
            log.exception('job %s failed', name)
    return run


def start_scheduler():
    s = AsyncIOScheduler(timezone=TZ)
    for name, cron in SCHEDULE.items():
        s.add_job(_wrap(name), CronTrigger(timezone=TZ, **cron), id=name, max_instances=1, coalesce=True)
    s.start()
    return s
