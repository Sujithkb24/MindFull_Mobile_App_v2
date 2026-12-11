import logging

from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from starlette.exceptions import HTTPException

from .utils import rid_var

log = logging.getLogger('mindfull')


class AppError(Exception):
    def __init__(self, status, code, message=None, details=None):
        self.status, self.code = status, code
        self.message = message or code.replace('_', ' ')
        self.details = details


def envelope(code, message, details=None):
    e = {'code': code, 'message': message, 'requestId': rid_var.get()}
    if details is not None:
        e['details'] = details
    return {'error': e}


def install_handlers(app):
    @app.exception_handler(AppError)
    async def _app(r, e):
        return JSONResponse(envelope(e.code, e.message, e.details), e.status)

    @app.exception_handler(HTTPException)
    async def _http(r, e):
        code = {404: 'not_found', 405: 'method_not_allowed'}.get(e.status_code, 'http_error')
        return JSONResponse(envelope(code, str(e.detail)), e.status_code)

    @app.exception_handler(RequestValidationError)
    async def _val(r, e):
        det = [{'loc': [str(x) for x in i['loc']], 'msg': i['msg']} for i in e.errors()]
        return JSONResponse(envelope('validation_error', 'Invalid request', det), 422)

    @app.exception_handler(Exception)
    async def _any(r, e):
        log.exception('unhandled')
        return JSONResponse(envelope('internal_error', 'Internal error'), 500)
