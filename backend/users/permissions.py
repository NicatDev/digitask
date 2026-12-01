"""İstifadəçi/rol/region idarəetməsi üçün icazələr."""
from rest_framework.permissions import SAFE_METHODS, BasePermission


def is_user_admin(user):
    """Superuser, yaxud aktiv rolu "admin" / "super admin" olan istifadəçi."""
    if not user or not user.is_authenticated:
        return False
    if user.is_superuser:
        return True
    role = getattr(user, "role", None)
    return bool(role and role.is_active and (role.is_admin or role.is_super_admin))


class IsAdminOrReadOnly(BasePermission):
    """Daxil olan hər kəs oxuya bilər; dəyişiklik yalnız administratorlara."""

    message = "Bu əməliyyat yalnız administratorlar üçündür."

    def has_permission(self, request, view):
        if not (request.user and request.user.is_authenticated):
            return False
        return request.method in SAFE_METHODS or is_user_admin(request.user)


class IsAdminUserRole(BasePermission):
    """Oxumaq da daxil olmaqla yalnız administratorlar."""

    message = "Bu bölmə yalnız administratorlar üçündür."

    def has_permission(self, request, view):
        return is_user_admin(request.user)
