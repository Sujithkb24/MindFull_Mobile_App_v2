import logging

log = logging.getLogger('mindfull.outbound')


async def send_invite(contact, code):
    log.info('guardian invite to %s code=%s', contact, code if contact else '')


async def send_email(to, subject, body):
    log.info('email to=%s subject=%s', to, subject)


async def send_sms(to, body):
    log.info('sms to=%s', to)
