# Edge Computing vs. Cloud Computing
## Wireless and Mobile Computing Project

## 1. Project Overview

يهدف هذا المشروع إلى مقارنة أداء معالجة الصور باستخدام الحوسبة الطرفية (Edge Computing) والحوسبة السحابية (Cloud Computing).

تم تطوير تطبيق باستخدام Flutter يسمح للمستخدم باختيار صورة وإرسالها إلى أحد خادمين:

- **Edge Server:** خادم محلي يعمل على جهاز الكمبيوتر.
- **Cloud Server:** خادم مستضاف على الإنترنت باستخدام Render.

يقوم الخادم بتحويل الصورة إلى تدرجات الرمادي (Grayscale)، ثم يعيد الصورة الناتجة إلى التطبيق.

يتم قياس ومقارنة مجموعة من مؤشرات الأداء، مثل زمن الاستجابة، وزمن المعالجة، ومعدل نقل البيانات، ونسبة نجاح الطلبات.

---

## 2. Team Members

| Student Name | University ID | Responsibility |
|---|---|---|
| Firas Saeed Yusuf Abu Kweik | 2300901082 | Flutter Frontend Development |
| Mohammad Sami Mohammad Badr Abu-Snineh | 2300901083 | Backend and API Development |

**Course:** Wireless and Mobile Computing  
**Instructor:** Dr. Khaled Btiha

---

## 3. Technologies Used

### Frontend
- Flutter
- Dart
- Dio
- Image Picker

### Backend
- Node.js
- Express.js
- TypeScript
- Multer
- Sharp

### Deployment
- Render
- GitHub

---

## 4. System Architecture

يتكون النظام من ثلاثة مكونات رئيسية:

1. Flutter Application: واجهة المستخدم لاختيار الصور وإرسال الطلبات وعرض النتائج.
2. Edge Backend: خادم محلي يستقبل الصور ويعالجها.
3. Cloud Backend: خادم مستضاف على Render ينفذ عملية المعالجة نفسها.

### Processing Workflow

1. يختار المستخدم صورة من التطبيق.
2. يحدد الخادم المستهدف (Edge أو Cloud).
3. يرسل التطبيق الصورة إلى Backend باستخدام HTTP POST.
4. يستقبل الخادم الصورة ويعالجها باستخدام Sharp.
5. يحول الخادم الصورة إلى Grayscale.
6. يعيد الخادم الصورة الناتجة إلى التطبيق.
7. يعرض التطبيق النتائج ومؤشرات الأداء.

---

## 5. API Endpoints

### Health Check

**Method:** GET

**Endpoint:**
```text
/health
```

يستخدم للتحقق من أن الخادم يعمل ويستجيب للطلبات.

### Image Processing

**Method:** POST

**Endpoint:**
```text
/process-image
```

**Request Type:**
```text
multipart/form-data
```

**Required Field:**
```text
image
```

**Response:**
- Processed image in PNG format.
- Processing time in the response header:

```text
X-Processing-Time-Ms
```

### File Restrictions

- Supported formats: JPEG and PNG.
- Maximum image size: 10 MB.

---

## 6. Cloud Server

تم نشر نسخة Cloud من Backend باستخدام Render.

**Cloud API Base URL:**
```text
https://edge-cloud-image-processing-api.onrender.com
```

**Health Check:**
```text
https://edge-cloud-image-processing-api.onrender.com/health
```

**Image Processing:**
```text
https://edge-cloud-image-processing-api.onrender.com/process-image
```

---

## 7. Requirements

قبل تشغيل المشروع، تأكد من تثبيت:

- Node.js and npm.
- Flutter SDK.
- Dart SDK (comes with Flutter).
- Git.
- Visual Studio Code or another suitable IDE.

للتحقق من التثبيت:

```bash
node --version
npm --version
flutter --version
dart --version
```

---

## 8. Backend Setup and Installation

### Step 1: Clone the Repository

```bash
git clone https://github.com/AbuSnineh-dev/edge-cloud-image-processing-API.git
```

### Step 2: Open the Project Directory

```bash
cd edge-cloud-image-processing-API
```

### Step 3: Install Dependencies

```bash
npm install
```

### Step 4: Start the Local Edge Server

```bash
npm run dev
```

يعمل الخادم المحلي افتراضيًا على:

```text
http://localhost:3000
```

### Step 5: Verify the Backend

افتح الرابط التالي في المتصفح:

```text
http://localhost:3000/health
```

يجب أن يعيد الخادم استجابة توضح أن الخدمة تعمل.

---

## 9. Flutter Application Setup

افتح نافذة Terminal جديدة، وانتقل إلى مجلد Flutter:

```bash
cd flutter_client
```

### Step 1: Install Flutter Dependencies

```bash
flutter pub get
```

### Step 2: Run the Application

لتشغيل التطبيق على Chrome:

```bash
flutter run -d chrome
```

أو لتشغيله على جهاز متصل:

```bash
flutter devices
```

ثم:

```bash
flutter run -d DEVICE_ID
```

استبدل `DEVICE_ID` بمعرّف الجهاز الظاهر في نتيجة الأمر السابق.

---

## 10. Wi-Fi Configuration

عند تشغيل Flutter على جهاز مختلف عن جهاز Edge Backend، يجب أن يكون الجهازان متصلين بالشبكة المحلية نفسها.

### Local Edge Connection

يجب استخدام عنوان IP الخاص بجهاز الكمبيوتر بدلًا من `localhost`.

مثال:

```text
http://192.168.1.100:3000
```

العنوان أعلاه مثال فقط، ويجب استبداله بعنوان IP الفعلي لجهاز الكمبيوتر.

لمعرفة عنوان IP على Windows:

```powershell
ipconfig
```

ابحث عن IPv4 Address ضمن محول الشبكة المتصل.

### Important Notes

- يجب أن يكون Edge Backend قيد التشغيل.
- يجب السماح بالاتصال عبر المنفذ 3000 في إعدادات Firewall عند الحاجة.
- يجب أن يكون الهاتف والكمبيوتر على الشبكة المحلية نفسها عند الاتصال عبر Wi-Fi.
- عند تشغيل Flutter على Chrome في الكمبيوتر نفسه، يمكن استخدام `http://localhost:3000`.

### Wireless Technology

يعتمد الاتصال في النسخة الحالية على Wi-Fi وHTTP.

**Bluetooth Low Energy (BLE) is not implemented in this project.**

---

## 11. Testing Scenarios

يتضمن المشروع سيناريوهات اختبار لمقارنة أداء Edge وCloud:

| Scenario | Description |
|---|---|
| B – Basic Test | اختبار أساسي لمعالجة الصور ومقارنة الخادمين. |
| N – Number of Clients | دراسة أثر زيادة عدد الطلبات المتزامنة. |
| S – Image Size | دراسة أثر اختلاف أحجام الصور. |
| F – Failure Test | دراسة سلوك الاتصال عند انقطاع الإنترنت يدويًا. |

ملاحظة: العملاء الافتراضيون في سيناريو N يمثلون طلبات متزامنة من التطبيق نفسه، وليسوا أجهزة فعلية مستقلة.

---

## 12. Performance Metrics

يتم استخدام المؤشرات التالية في المقارنة:

- Upload Throughput
- Download Throughput
- Total Data Transferred
- Total Response Time
- Server Processing Time
- Success Rate

تعتمد النتائج على ظروف الشبكة وحجم الصور وموارد الخادم والجهاز المستخدم.

---

## 13. Important Notes

- تتم معالجة الصور في الذاكرة باستخدام Multer وSharp.
- لا يستخدم المشروع قاعدة بيانات لتخزين الصور.
- لا يتم حفظ الصور المعالجة في قاعدة بيانات.
- لا يحتوي النظام على آلية تحويل تلقائي بين Edge وCloud عند فشل الاتصال.
- يجب تشغيل Edge Backend محليًا عند إجراء اختبارات Edge.
- يحتاج الاتصال بالخادم المحلي من هاتف إلى استخدام عنوان IP الخاص بالكمبيوتر بدلًا من localhost.

---

## 14. Repository

**GitHub Repository:**

https://github.com/AbuSnineh-dev/edge-cloud-image-processing-API

**Cloud Backend:**

https://edge-cloud-image-processing-api.onrender.com/

---

## 15. Academic Purpose

تم تطوير هذا المشروع لأغراض أكاديمية ضمن مساق Wireless and Mobile Computing، بهدف دراسة ومقارنة الحوسبة الطرفية والحوسبة السحابية من خلال تطبيق عملي لمعالجة الصور.
