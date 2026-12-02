"""Error codes thrown as AppError (Convex `ConvexError<string>`). `NO_AUTORIZADO` means the
session is missing or expired and makes clients sign out, so a resource that exists but belongs to
someone else is reported as `NO_ENCONTRADO` instead. The class lives in rc.runtime."""

from __future__ import annotations

from ..runtime import AppError, app_error

ERROR_CODES = (
    "NO_AUTORIZADO",
    "NO_ENCONTRADO",
    "DATOS_INVALIDOS",
    "TELEFONO_INVALIDO",
    "TELEFONO_REGISTRADO",
    "CODIGO_VENCIDO",
    "DEMASIADOS_CODIGOS",
    "SMS_NO_DISPONIBLE",
    "CLABE_INVALIDA",
    "CLABE_REPETIDA",
    "CLABE_DE_PRUEBA",
    "CUENTA_NO_VALIDA",
    "INQUILINO_EXISTE",
    "TELEFONO_PROPIO",
    "UNIDAD_OCUPADA",
    "SOLO_MODO_FAKE",
    "YA_PAGADO",
    "SOLICITUD_PENDIENTE",
    "CELULAR_NO_PERMITIDO",
    "MONTO_NO_PERMITIDO",
    "RENTA_TERMINADA",
    "CONSENTIMIENTO_REQUERIDO",
    "SIN_HISTORIAL",
    "NO_DECLARADO",
    "INVITACION_NO_DISPONIBLE",
)

__all__ = ["AppError", "app_error", "ERROR_CODES"]
