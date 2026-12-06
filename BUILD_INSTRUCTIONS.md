# Build Instructions for SMS System

## 🚨 **Known Issue: Windows Build with firebase_messaging**

The Windows build currently has a CMake configuration error with `firebase_messaging` v15+ and its `jni` dependency. This is an upstream package issue, not a code issue.

**Impact**: Windows desktop builds fail during compilation.

**Solution**: Use Chrome for development testing, Android for production parent app.

---

## ✅ **Development & Testing**

### **For UI Development (Recommended)**
```bash
flutter run -d chrome
```
- All screens and UI work perfectly
- Navigation, forms, lists, etc.
- Quick hot reload
- No build issues
- ❌ Push notifications don't work (web limitation)

### **For Full Functionality Testing**
```bash
flutter run -d android
```
- Complete app with all features
- Push notifications work
- WhatsApp integration
- Deep linking
- Full Module 7 testing

---

## 📦 **Production Builds**

### **For Android (Parent Mobile App)**
```bash
flutter build apk --release
```
**Includes**: 
- ✅ All features
- ✅ Push notifications
- ✅ WhatsApp integration
- ✅ Module 7 complete

### **For iOS (Parent Mobile App)**
```bash
flutter build ios --release
```
**Includes**: Same as Android

### **For Windows (School Desktop) - Currently Blocked**
```bash
flutter build windows --release
```
**Status**: ❌ Build fails due to firebase_messaging CMake issue

**Workaround Options**:
1. **Wait for upstream fix** - firebase_messaging team to fix Windows compatibility
2. **Use web build** - Deploy as PWA for schools
3. **Build on older Flutter SDK** - May work with older firebase_messaging versions

---

## 🏫 **Deployment Strategy**

### **Recommended Approach**

1. **Parent App (Mobile)**:
   - Build for Android/iOS
   - Deploy to Play Store / App Store
   - Full Module 7 functionality including push notifications

2. **School Management (Desktop)**:
   - **Option A**: Deploy as **Progressive Web App** (PWA)
     ```bash
     flutter build web --release
     ```
     - Works on any desktop browser
     - No installation needed
     - All management features work
     - No push notifications (not needed for staff)
   
   - **Option B**: Wait for Windows build fix
     - Monitor firebase_messaging package updates
     - Test with newer Flutter versions

---

## 🎯 **What Works Where**

| Feature | Chrome (Dev) | Android | Windows | Web (Deploy) |
|---------|-------------|---------|---------|--------------|
| Student Management | ✅ | ✅ | ❌ Build Error | ✅ |
| Fee Management | ✅ | ✅ | ❌ Build Error | ✅ |
| Attendance | ✅ | ✅ | ❌ Build Error | ✅ |
| Exams & Results | ✅ | ✅ | ❌ Build Error | ✅ |
| Reports & PDFs | ✅ | ✅ | ❌ Build Error | ✅ |
| Announcements UI | ✅ | ✅ | ❌ Build Error | ✅ |
| Notification Log | ✅ | ✅ | ❌ Build Error | ✅ |
| WhatsApp Queue | ✅ | ✅ | ❌ Build Error | ✅ |
| Push Notifications | ❌ | ✅ | ❌ | ❌ |
| Deep Linking | ❌ | ✅ | ❌ | ❌ |

---

## 💡 **Module 7 Status**

✅ **Module 7 is complete and working!**

- All code is correct and functional
- Push notifications work on Android/iOS
- Windows build issue is a dependency problem, not a code problem
- Use Chrome for development, Android for full testing

---

## 🔧 **Temporary Workaround (If You Must Build Windows)**

If you absolutely need a Windows build right now:

1. Comment out firebase_messaging in pubspec.yaml
2. Create stub implementations for push services
3. Build without push notification support

This is not recommended as it requires code changes. Better to use web deployment for schools.

