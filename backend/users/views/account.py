from rest_framework import viewsets, filters, status
from rest_framework.decorators import action
from rest_framework.response import Response
from rest_framework.parsers import MultiPartParser, FormParser, JSONParser
from rest_framework.permissions import IsAuthenticated
from ..models import User, Role, UserFcmDevice
from ..serializers import UserSerializer, RoleSerializer
from ..permissions import IsAdminOrReadOnly, is_user_admin

# İstifadəçi özü-özünə bu sahələri dəyişə bilməz (səlahiyyət artırmaq olmasın)
SELF_PROTECTED_FIELDS = ('role', 'group', 'is_active')

class BaseSoftDeleteViewSet(viewsets.ModelViewSet):
    def perform_destroy(self, instance):
        instance.is_active = False
        instance.save()
    
    # def get_queryset(self):
    #     return super().get_queryset().filter(is_active=True)

class RoleViewSet(BaseSoftDeleteViewSet):
    queryset = Role.objects.all()
    serializer_class = RoleSerializer
    permission_classes = [IsAdminOrReadOnly]
    filter_backends = [filters.SearchFilter]
    search_fields = ['name', 'description']

class UserViewSet(BaseSoftDeleteViewSet):
    queryset = User.objects.all()
    serializer_class = UserSerializer
    permission_classes = [IsAdminOrReadOnly]
    filter_backends = [filters.SearchFilter]
    search_fields = ['username', 'email', 'first_name', 'last_name']
    parser_classes = [MultiPartParser, FormParser, JSONParser]

    @action(detail=True, methods=['post'])
    def change_password(self, request, pk=None):
        user = self.get_object()
        password = request.data.get('password')
        if password:
            user.set_password(password)
            user.save()
            return Response({'status': 'password set'})
        return Response({'error': 'password required'}, status=status.HTTP_400_BAD_REQUEST)

    @action(detail=False, methods=['get', 'patch'], permission_classes=[IsAuthenticated])
    def me(self, request):
        if request.method == 'PATCH':
            if not is_user_admin(request.user) and any(f in request.data for f in SELF_PROTECTED_FIELDS):
                return Response(
                    {'detail': 'Rol, qrup və aktivliyi yalnız administrator dəyişə bilər.'},
                    status=status.HTTP_403_FORBIDDEN,
                )
            serializer = self.get_serializer(request.user, data=request.data, partial=True)
            if serializer.is_valid():
                serializer.save()
                return Response(serializer.data)
            return Response(serializer.errors, status=status.HTTP_400_BAD_REQUEST)
        
        serializer = self.get_serializer(request.user)
        return Response(serializer.data)

    @action(detail=False, methods=['post'], url_path='me/change_password', permission_classes=[IsAuthenticated])
    def me_change_password(self, request):
        old_password = request.data.get('old_password')
        new_password = request.data.get('new_password')
        
        if not old_password or not new_password:
            return Response({'error': 'old_password ve new_password tələb olunur'}, status=status.HTTP_400_BAD_REQUEST)
        
        if not request.user.check_password(old_password):
            return Response({'error': 'Köhnə parol yanlışdır'}, status=status.HTTP_400_BAD_REQUEST)
        
        request.user.set_password(new_password)
        request.user.save()
        return Response({'status': 'Parol uğurla dəyişdirildi'})

    @action(detail=False, methods=['post'], url_path='register-fcm-token', permission_classes=[IsAuthenticated])
    def register_fcm_token(self, request):
        """FCM token qeydiyyatı — hər platform üçün bir cihaz (web / android / ios)."""
        token = (request.data.get('fcm_token') or '').strip()
        if not token:
            return Response({'error': 'fcm_token is required'}, status=status.HTTP_400_BAD_REQUEST)

        raw_platform = (request.data.get('platform') or '').strip().lower()
        allowed = {v for v, _ in UserFcmDevice.Platform.choices}
        platform = raw_platform if raw_platform in allowed else UserFcmDevice.Platform.UNKNOWN.value

        # Eyni token başqa istifadəçidədirsə — sil (token tək “sahib”ə məxsus olmalıdır).
        UserFcmDevice.objects.filter(token=token).exclude(user=request.user).delete()

        UserFcmDevice.objects.update_or_create(
            user=request.user,
            platform=platform,
            defaults={'token': token},
        )
        return Response({'status': 'FCM token registered', 'platform': platform})
