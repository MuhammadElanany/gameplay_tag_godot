# Gameplay Tags لمحرك Godot

[![Godot 4.4+](https://img.shields.io/badge/Godot-4.4%2B-478cbf?logo=godotengine&logoColor=white)](https://godotengine.org)
[![License: MIT](https://img.shields.io/github/license/MuhammadElanany/gameplay_tag_godot)](LICENSE)
[![Version](https://img.shields.io/badge/version-1.5.2-blue)](addons/gameplay_tags/plugin.cfg)

[English](README.md) | **العربية**

نظام **Gameplay Tags** هرمي لـ Godot 4 مبني على فكرة الـ Tags في Gameplay Ability System (GAS) الخاص بـ Unreal Engine. استخدمه بدل الـ Booleans المتناثرة والـ Node Groups المسطّحة لتمثيل:

| النوع | مثال |
|---|---|
| الحالات | `State.Debuff.Stunned` |
| القدرات | `Ability.Magic.Fireball` |
| أنواع الضرر | `Damage.Element.Fire` |
| الشروط المعقدة | `AND` / `OR` / `NOT` عبر `GameplayTagQuery` |

تُدار الـ Tags مركزيًا من **Project Settings**، وتُختار من شجرة داخل **Inspector**، وتُولَّد تلقائيًا كثوابت GDScript مقسّمة إلى نطاقات (`Tags.State.Debuff.STUNNED`) بحيث يتحول الخطأ الإملائي إلى خطأ يظهر مباشرة بدل أن يمر بصمت.

## المميزات

- **بحث هرمي وتام.** `has_tag(&"State.Debuff")` تطابق `State.Debuff.Stunned`، و`has_tag_exact()` تفحص الـ Tag نفسه فقط. تخزّن الحاوية الـ Tags النشطة الصريحة فقط مع الـ Tags الأب الضمنية منزوعة التكرار، والبحث لا يحجز ذاكرة.
- **عدّاد تراكمي (Stacks).** إذا طبّق مصدران `State.Debuff.Stunned` وانتهى أحدهما، يبقى الـ Tag نشطًا حتى يزيله المصدر الثاني.
- **استعلامات قابلة للتركيب.** `GameplayTagQuery` تدعم `ALL` / `ANY` / `NONE` (هرمية أو تامة) مع `AND` / `OR` / `NOR` المتداخلة، وتُقيَّم بتمريرة واحدة مع short-circuit وبدون allocations. الدورات مرفوضة.
- **ثوابت آمنة ومقسّمة إلى نطاقات.** يولّد المولّد `generated/tags.gd` مع سكربت لكل namespace في `generated/tags_ns/`. كل namespace يُحمَّل مسبقًا كثابت، فيقدّم GDScript language server إكمالًا تلقائيًا في كل مستوى (`Tags.State.Debuff.` يقترح `SILENCED` و`STUNNED` و`SELF`)، و`SELF` يعطيك الـ Tag الأب الخاص بالـ namespace (`Tags.State.Debuff.SELF`). ولا حاجة إلى Autoload.
- **فهرسة الاستخدامات على مستوى المشروع.** اضغط بالزر الأيمن على أي Tag في المنتقي واختر **Find Usages...**. تفحص الفهرسة ملفات `.gd` و`.tscn` و`.tres` بحثًا عن الثوابت المولَّدة ونصوص الـ Tags المقتبسة الحرفية (بما فيها Tags الجذر المكوّنة من مقطع واحد)، ثم تعرض الأعداد لكل ملف. وتتجاوز `res://addons/` وملفات مصادر الـ Tags المُعدَّة.
- **إعادة تسمية وحذف آمنان.** إعادة تسمية عائلة Tag تعيد كتابة الثوابت المولَّدة المباشرة ونصوص الـ Tags المقتبسة الدقيقة، وتحفظ Redirects للبيانات المتسلسلة القديمة، وتتراجع إذا فشل الحفظ. وحذف عائلة Tag ما زالت مُشارًا إليها ممنوع مع عرض ملخص الاستخدامات. ولا تغيّر إعادة التسمية والحذف إلا الـ Tags المخزّنة في Project Settings؛ فعائلات الـ Tags التي تحتوي Tagًا معرَّفًا في مصدر خارجي للقراءة فقط وتُمنع مع رسالة تسمّي ملف المصدر. كما تنبّه نافذة إعادة التسمية إلى حفظ المشاهد والسكربتات المفتوحة أولًا.
- **تكامل مع الـ Inspector.** منتقٍ شجري lazy-load لـ `GameplayTagContainer` و`Array[StringName]` و`StringName` مفرد و`GameplayTagQuery`، مع بحث، وقائمة سياق (Add وRename وDelete وFind Usages...)، وتسجيل Tags جديدة من القائمة نفسها، وتمييز الـ Tags غير المسجّلة باللون البرتقالي، وأيقونة الـ Tag، ودعم تلقائي لـ Undo/Redo.
- **إشارات تفاعلية.** `tag_added` و`tag_removed` و`tag_count_changed` و`tags_changed`، بالإضافة إلى `gameplay_event` للأحداث اللحظية غير المخزّنة. وتُرسل الإشارات بالترتيب؛ والتعديلات التي يجريها المستمعون أثناء التسليم تُطابَق (queued) وتُسلَّم بعد الدفعة الحالية.
- **مناسب للشبكة والحفظ.** صيغة `PackedStringArray` مدمجة ومرتبة (`"Tag*N"`) مع قبول الصيغة القديمة المكررة، و`apply_packed_array()` تطلق الإشارات للفروقات الفعلية فقط. كما يعرض `GameplayTagRegistry` جدول فهارس شبكي حتميًا وبصمة 32 بت للجدول يمكنك مقارنتها في كود الشبكة الخاص بك لرفض جداول الـ Tags غير المتطابقة قبل فكّ فهارس الشبكة (فصيغة المصفوفة المدمجة تحمل أسماء الـ Tags لا فهارس الشبكة).
- **سجل وقاعدة API هرمية وقت اللعب.** يحاكي `GameplayTagRegistry` مدير `UGameplayTagsManager` في Unreal على المستوى الذي يحتاجه هذا البلاجين: `request_tag()` و`is_registered()` وتعداد الأب/الابن/الجذر والبحث عن التعليقات والمصادر وجدول فهارس شبكي حتمي. كما يسمح `register_tag()` / `unregister_tag()` الاختياري في الذاكرة للمودات وكود اللعب بإضافة Tags وقت اللعب.
- **تحقق صارم (اختياري).** فعّل `strict_validation` ليجعل `GameplayTagContainer` يرفض أي Tag غير موجود في الشجرة المسجّلة (أسماء الـ namespaces الأب الضمنية ما زالت تُحسب). رائع لالتقاط الأخطاء الإملائية في بيانات الحفظ والـ payloads الشبكية.
- **تعليقات الـ Tags والمصادر الخارجية.** يمكن للـ Tags حمل تعليق توثيقي (يظهر في توثيق `##` المولَّد والإكمال التلقائي)، كما يمكنك تحميل Tags إضافية من مصادر `.json` أو `.csv` أو `.tres`/`.res` (مورد `GameplayTagTable`). Tags المشروع تأتي أولًا وتعليقاتها تتغلب على تعليقات المصدر. والـ Tags المعرَّفة في المصادر للقراءة فقط في المنتقي.
- **توليد أكواد محصَّن.** تُكتب الملفات المولَّدة ذريًا (atomic)، ولا يكتب المولّد فوق أو يحذف أي ملف لا يبدأ بترويسة auto-generated، ويتحقق من وجود كل الملفات المتوقعة قبل التخطي، ويعالج سكربتات الـ namespace المحذوفة أثناء الجلسة، ويُدخل إصدار الـ codegen في حالة إعادة التوليد. مع أمر CLI بلا واجهة للتحقق من الانحراف في الـ CI الخاص بمشروعك.
- **إعادة تسمية آمنة (Redirects).** جدول Redirects يحوّل أسماء الـ Tags القديمة إلى الجديدة عند تحميل البيانات المتسلسلة.
- **توثيق داخل المحرر.** كل عضو عام له تعليقات `##` تظهر في مساعدة F1.

## المتطلبات

- **Godot 4.4 أو أحدث** (الكود يستخدم الـ typed dictionaries).

## التثبيت

1. حمّل المستودع (**Code > Download ZIP**) أو استنسخه:
   ```bash
   git clone https://github.com/MuhammadElanany/gameplay_tag_godot.git
   ```
2. انسخ المجلد `addons/gameplay_tags` إلى مجلد `addons` في مشروعك. يجب أن يبقى المسار `res://addons/gameplay_tags/` لأن الملفات تستدعي بعضها بـ `preload` عبر هذا المسار.
3. أعد تحميل المشروع (**Project > Reload Current Project**).
4. فعّل **Gameplay Tags Editor** من **Project Settings > Plugins**.

عند التفعيل لأول مرة يُولِّد البلاجين الملف `res://addons/gameplay_tags/generated/tags.gd` وسكربتات الـ namespace الخاصة به في `res://addons/gameplay_tags/generated/tags_ns/`، ويسجّل إعداداته تحت **Project Settings > Gameplay Tags > Config**.

```
res://addons/gameplay_tags/
├── plugin.cfg
├── plugin.gd                      # الإعدادات ودورة حياة التوليد التلقائي
├── icon.svg                       # أيقونة الـ Tag المستخدمة في المنتقي
├── core/                          # سكربتات وقت اللعب
│   ├── gameplay_tag_container.gd  # الحالة وقت اللعب
│   ├── gameplay_tag_query.gd      # استعلامات AND / OR / NOT
│   ├── gameplay_tag_registry.gd   # واجهة برمجية للسجل الهرمي وقت اللعب
│   ├── gameplay_tag_settings.gd   # مسارات الإعدادات والتنظيف والـ Redirects
│   └── gameplay_tag_table.gd      # مورد جدول Tags قابل لإعادة الاستخدام (مصادر خارجية)
├── editor/                        # سكربتات المحرر فقط
│   ├── tag_editor_property.gd     # واجهة المنتقي
│   ├── tag_inspector_plugin.gd    # يربط الـ Inspector بالمنتقيات
│   └── gameplay_tag_usage_index.gd  # فاحص وكاتب مراجع الاستخدامات في المشروع
├── codegen/                       # مولّد الأكواد + نقطة دخول CI
│   ├── gameplay_tag_codegen.gd    # مولّد الأكواد وفحص السلامة والكتابة الذرية
│   └── gameplay_tag_codegen_cli.gd  # نقطة دخول --check للـ CI
└── generated/                     # ملفات مولَّدة تلقائيًا (احفظها في المستودع)
    ├── tags.gd                    # السكربت الجذري المولَّد
    └── tags_ns/                   # سكربتات الـ namespace المولَّدة
```

## البدء السريع

```gdscript
extends CharacterBody3D

@export var tags: GameplayTagContainer   # كل نسخة من المشهد تحصل على نسختها الخاصة
@export var can_cast: GameplayTagQuery

func _ready() -> void:
	if tags == null:
		tags = GameplayTagContainer.new()
	tags.tag_added.connect(_on_tag_added)
	tags.tag_count_changed.connect(_on_stacks_changed)

func stun(duration: float) -> void:
	tags.add_tag(Tags.State.Debuff.STUNNED)
	await get_tree().create_timer(duration).timeout
	tags.remove_tag(Tags.State.Debuff.STUNNED)

func try_cast() -> void:
	if tags.has_tag(Tags.State.Debuff.SELF):     # أي Debuff (مطابقة هرمية)
		return
	if tags.matches_query(can_cast):
		cast_fireball()
```

### المطابقة الهرمية مقابل المطابقة التامة

```gdscript
tags.add_tag(&"State.Debuff.Stunned")

tags.has_tag(&"State.Debuff")                 # true  (الأب يطابق أي ابن)
tags.has_tag(&"State")                        # true
tags.has_tag_exact(&"State.Debuff")           # false
tags.has_tag_exact(&"State.Debuff.Stunned")   # true
```

### عدّاد الـ Stacks

```gdscript
tags.add_tag(&"State.Debuff.Stunned")      # العدّاد = 1  -> tag_added
tags.add_tag(&"State.Debuff.Stunned")      # العدّاد = 2  -> tag_count_changed فقط
tags.remove_tag(&"State.Debuff.Stunned")   # العدّاد = 1  -> ما زال نشطًا
tags.remove_tag(&"State.Debuff.Stunned")   # العدّاد = 0  -> tag_removed
```

### المنع والشروط في أنظمتك الخاصة

```gdscript
@export_custom(PROPERTY_HINT_NONE, "GameplayTag") var blocked_tags: Array[StringName] = []

func can_apply(target_tags: GameplayTagContainer) -> bool:
	for blocked: StringName in blocked_tags:
		if target_tags.has_tag(blocked):   # &"State.Debuff" تمنع أي Debuff
			return false
	return true
```

### الأحداث اللحظية

```gdscript
tags.gameplay_event.connect(func(event_tag: StringName, payload: Variant) -> void:
	if event_tag == &"Event.Hit":
		print("Hit for ", payload["damage"])

tags.send_event(&"Event.Hit", {"damage": 12})   # لا يُخزَّن داخل الحاوية
```

## الـ Inspector

| الـ Export | النتيجة |
|---|---|
| `@export var c: GameplayTagContainer` | منتقٍ متعدد الاختيار لحقل `initial_tags` |
| `@export_custom(PROPERTY_HINT_NONE, "GameplayTag") var t: StringName` | منتقٍ لـ Tag واحد |
| `@export var gameplay_tag: StringName` | منتقٍ لـ Tag واحد (حسب الاسم) |
| `@export_custom(PROPERTY_HINT_NONE, "GameplayTag") var ts: Array[StringName]` | منتقٍ متعدد الاختيار |
| `@export var gameplay_tags: Array[StringName]` | منتقٍ متعدد الاختيار (حسب الاسم) |
| `@export var q: GameplayTagQuery` | محرر الاستعلام (يعرض `tags` أو `sub_queries` حسب النوع؛ و`tags` تستخدم منتقي الـ Tags) |

تفاصيل المنتقي:

- تظهر أيقونة الـ Tag (`icon.svg`) على زر الفتح وعلى شرائح الـ Tags.
- تُبنى الشجرة عند أول ضغطة فقط، وتُطوى على الاختيار الحالي.
- البحث يغيّر الظهور فقط دون إعادة بناء الشجرة.
- اكتب اسمًا في خانة **New tag** أسفل القائمة لتسجيله في Project Settings (يُحفظ فورًا). ولتسجيل ابن تحت Tag معيّن، اضغط بالزر الأيمن على الـ Tag واختر **Add**.
- الزر الأيمن على أي Tag في الشجرة يفتح **Add** و**Rename** و**Delete** و**Find Usages...** (انظر قسم فهرسة الاستخدامات وإعادة التسمية والحذف). ولا تغيّر **Rename** و**Delete** إلا الـ Tags المخزّنة في Project Settings؛ فعائلة الـ Tag التي تحتوي Tagًا معرَّفًا في مصدر خارجي تُمنع، ويسمّي سطر الحالة ملف المصدر.
- الـ Tags غير المسجّلة (أخطاء إملائية أو أسماء قديمة) تظهر باللون **البرتقالي** مع tooltip.
- سطر الحالة أسفل القائمة يعرض رسائل النجاح وأخطاء التحقق ورسائل منع Tags المصادر للإضافة وإعادة التسمية والحذف.
- في وضع الاختيار المتعدد تظهر الـ Tags المختارة كشرائح (pills)، والضغط على الشريحة يزيل ذلك الـ Tag، ويُعاد استخدام أزرار الشرائح بدل إنشائها من جديد.
- تُفتح القائمة إلى الأعلى إذا لم يوجد مكان أسفل الزر.

المنتقي يدعم خصائص `StringName` و`Array[StringName]` فقط (وليس `String` أو `PackedStringArray`).

## فهرسة الاستخدامات وإعادة التسمية والحذف

الضغط بالزر الأيمن على أي Tag في شجرة المنتقي يفتح قائمة سياق:

| الإجراء | السلوك |
|---|---|
| **Add** | يسجّل Tag ابنًا تحت الـ Tag المحدد (أدخل اسم الابن في خانة **New tag**). |
| **Find Usages...** | يفتح تقريرًا للقراءة فقط بعدد المراجع وكل ملف وملاحظات الفحص. |
| **Rename** | يعيد تسمية الـ Tag وكل أبنائه المسجّلين ويسجّل Redirects. تعرض النافذة الاستخدامات الحالية وتنبّه إلى حفظ المشاهد والسكربتات المفتوحة أولًا. لا تُغيَّر إلا الـ Tags المخزّنة في Project Settings؛ فعائلة الـ Tag التي تحتوي Tagًا من مصدر خارجي تُمنع مع عرض مسار المصدر. |
| **Delete** | يحذف الـ Tag وكل أبنائه المسجّلين من Project Settings ويزيل Redirects الخاصة بالعائلة. تعرض النافذة الاستخدامات الحالية أولًا، ويُعطَّل زر **Delete** ما دام أي مرجع موجودًا. وتُمنع العائلة التي تحتوي Tagًا من مصدر خارجي. |

تفصح الفهرسة ملفات المشروع `.gd` و`.tscn` و`.tres` عند الطلب وتتعرّف على:

- تعبيرات الثوابت المولَّدة مثل `Tags.State.Debuff.STUNNED` و`Tags.State.Debuff.SELF` أو ثابت namespace مثل `Tags.State`؛
- نصوص الـ Tags المقتبسة الدقيقة مثل `&"State.Debuff.Stunned"` و`"State.Dead"` أو Tags الجذر المكوّنة من مقطع واحد مثل `&"State"`.

وتتجاوز كل مجلد `res://addons/` (فلا يُحصى البلاجين نفسه ولا أي بلاجين آخر ولا تُعاد كتابته)، والملفات المدرجة في `tag_sources`، والملفات التي تبدأ بالترويسة المولَّدة، والعناصر المخفية، والمجلدات الشائعة للكاش والـ VCS والاعتماديات (`.godot` و`.git` و`.import` و`node_modules`). والملفات الأكبر من 16 ميجابايت أو غير القابلة للقراءة تُتجاوز وتظهر كملاحظات فحص.

تشمل أعداد عائلة الـ Tag الـ Tag نفسه وكل أبنائه المسجّلين، وتنقسم إلى مراجع ثوابت مولَّدة ومراجع Tags مقتبسة.

**Rename** يعيد كتابة المراجع المباشرة للعائلة المُعاد تسميتها في ملفات المشروع (أبدًا داخل `res://addons/` أو ملفات مصادر الـ Tags المُعدَّة):

- تعبير الثابت المولَّد للـ leaf أو الـ namespace المُعاد تسميته (مع تحديث الأبناء و`SELF` أيضًا)، و
- نصوص الـ Tags المقتبسة الدقيقة لكل Tag مُعاد تسميته ولكل مسار أب داخل العائلة المُعاد تسميتها.

ثم يحدّث `registered_tags`، ويسجّل Redirects من كل Tag قديم في العائلة إلى اسمه الجديد، ويحفظ Project Settings. لا تُعدَّل أو تُحفظ إلا الـ Tags المخزّنة في Project Settings؛ فلا تُنسخ Tags المصادر إلى Project Settings أبدًا. وإذا تعذّر حفظ Project Settings تُستعاد الملفات المُعاد كتابتها. وإذا فشلت إعادة الكتابة في منتصف الطريق تُستعاد الملفات التي تغيّرت في ذلك النداء. وترفض إعادة التسمية إنشاء تعارض مع Tag موجود. ولأن الملفات المطابقة تُعاد كتابتها على القرص فورًا، احفظ المشاهد والسكربتات المفتوحة أولًا حتى لا يمحو المحرر التعديلات من مخازن مؤقتة قديمة.

**Delete** يحذف الـ Tags المسجّلة محليًا في العائلة وأي Redirects تشير إليها أو منها، لكن فقط عندما لا يوجد للعائلة أي مرجع مكتشف. وإلا تعرض النافذة ملخص الاستخدامات وتمنع التأكيد.

**الـ Tags المعرَّفة في المصادر للقراءة فقط:** إذا ظهر الـ Tag المحدد أو أي ابن في العائلة في مصدر Tags خارجي، تُمنع **Rename** و**Delete** معًا ويسمّي سطر الحالة ملف المصدر. عدّل ملف المصدر بدلًا من ذلك؛ وما زال بإمكانك إضافة Tags مشروع تحت namespace مصدر.

**الحدود:** المطابقة نحوية (syntactic) وليست فحص أنواع؛ فأي نص مقتبس يطابق اسم Tag مسجّل (بما فيه Tags الجذر المكوّنة من مقطع واحد) يُعامل كمرجع. فالنصوص المبنية ديناميكيًا (`"State." + name`) والـ aliases المحلية (`var state = Tags.State; state.DEAD`) والملفات بامتدادات غير مدعومة و`res://addons/` وملفات مصادر الـ Tags المُعدَّة والمجلدات المتجاوزة لا تُبلَّغ ولا تُعاد كتابتها. حدّث تلك المراجع يدويًا؛ والـ Redirects تُبقي البيانات المتسلسلة القديمة تعمل عند التحميل.

## مرجع الـ API

### `GameplayTagContainer`

**الإشارات**

| الإشارة | متى تُرسل |
|---|---|
| `tag_added(tag)` | انتقل عدّاد الـ Tag من 0 إلى 1 أو أكثر |
| `tag_removed(tag)` | وصل عدّاد الـ Tag إلى 0 |
| `tag_count_changed(tag, old_count, new_count)` | **أي** تغيير في عدّاد الـ Tag |
| `tags_changed` | تغيّرت مجموعة الـ Tags النشطة |
| `gameplay_event(event_tag, payload)` | استُدعيت `send_event()` |

ترتيب الإشارات للتغيير الواحد: `tag_added` / `tag_removed` ثم `tag_count_changed` ثم `tags_changed`. تُحدَّث كل الحالة الداخلية **قبل** أول إشارة، فأي دالة مستقبِلة ترى حاوية متسقة. وأثناء تسليم دفعة، تُطابَق (queued) التعديلات التي يجريها المستمعون وتُسلَّم بعد الدفعة الحالية بدل التعمق داخل الدفعة. وينطبق هذا على `clear()` و`apply_packed_array()` و`initial_tags` أيضًا.

**الدوال**

| الدالة | الوصف |
|---|---|
| `static from_tags(tags)` | إنشاء حاوية من قائمة Tags (Stack واحد لكل Tag) |
| `add_tag(tag, count = 1)` / `add_tags(tags)` | إضافة Stacks؛ `add_tag()` ترجع `true` إذا تغيّرت الحالة |
| `add_container(other)` | إضافة كل الـ Tags النشطة والـ Stacks من حاوية أخرى |
| `remove_tag(tag, force_remove_all = false)` / `remove_tags(tags, force_remove_all = false)` | إزالة Stack واحد، أو كل الـ Stacks عند `force_remove_all = true`؛ `remove_tag()` ترجع `true` إذا تغيّرت الحالة |
| `remove_tag_all(tag)` | إزالة كل الـ Stacks للـ Tag فورًا |
| `set_tag_count(tag, count)` | ضبط العدّاد بالضبط (القيمة `<= 0` تزيل الـ Tag) |
| `has_tag(tag)` | مطابقة هرمية (الـ Tag أو أي ابن نشط) |
| `has_tag_exact(tag)` | مطابقة تامة فقط |
| `has_any(tags)` / `has_all(tags)` | هرمية على قائمة |
| `has_any_exact(tags)` / `has_all_exact(tags)` | تامة على قائمة |
| `get_tag_count(tag)` | عدّاد الـ Tag الدقيق |
| `get_hierarchical_tag_count(tag)` | مجموع Stacks الـ Tag وكل أبنائه النشطين |
| `filter(filter_tags)` / `filter_exact(filter_tags)` | حاوية جديدة بالـ Tags النشطة المطابقة هرميًا / تمامًا مع الحفاظ على الـ Stacks |
| `matches_query(query)` | تقييم `GameplayTagQuery` (`null` ترجع `true`) |
| `send_event(tag, payload = null)` | إرسال حدث لحظي |
| `get_all_tags(include_parents = false)` / `get_parent_tags()` | الـ Tags الصريحة النشطة، والـ Tags الأب الضمنية المتتبَّعة |
| `size()` | عدد الـ Tags الصريحة النشطة |
| `is_empty()` / `clear()` / `reset()` | `reset()` مرادف لـ `clear()` |
| `create_runtime_copy()` | نسخة مستقلة (الـ Tags الأولية والـ Stacks الحالية) |
| `to_packed_array()` / `apply_packed_array(arr)` | تسلسل مدمج ومرتب للشبكة أو الحفظ |
| `get_debug_string()` / `_to_string()` | نص لشاشات الـ Debug |
| `static clear_ancestor_cache()` | دالة بلا تأثير باقية للتوافق الخلفي (لا يوجد كاش أسلاف عام) |
| `MAX_STACK_COUNT` | حد ثابت `1,000,000` Stack لكل Tag |

الحقل `initial_tags` هو القالب الذي يُطبَّق عند التحميل. إسناد مصفوفة جديدة يعيد الحاوية إلى هذا القالب ويطلق إشارات الفروقات، والعناصر المكررة تتحول إلى عدّادات Stacks على ذلك الـ Tag. أما الإضافة إلى المصفوفة الحالية في مكانها فلا تحدّث الحالة وقت التشغيل.

### `GameplayTagQuery`

| `MatchType` | المعنى |
|---|---|
| `ALL_TAGS` / `ANY_TAGS` / `NO_TAGS` | هرمية: كل / أي / لا واحد من `tags` |
| `ALL_TAGS_EXACT` / `ANY_TAGS_EXACT` / `NO_TAGS_EXACT` | نفسها بمطابقة تامة |
| `AND_QUERIES` | كل الـ sub-queries يجب أن تنجح |
| `OR_QUERIES` | واحد على الأقل يجب أن ينجح |
| `NOT_QUERIES` | لا يجوز أن ينجح أي واحد (NOR) |

```gdscript
var can_cast := GameplayTagQuery.all_of([
	GameplayTagQuery.make_all([Tags.State.Combat.SELF]),
	GameplayTagQuery.make_any([Tags.Ability.Magic.FIREBALL, &"Ability.Magic.IceBolt"]),
	GameplayTagQuery.make_none([Tags.State.DEAD, Tags.State.Debuff.SELF]),
])

print(can_cast.describe())
# (ALL(State.Combat) AND ANY(Ability.Magic.Fireball, Ability.Magic.IceBolt) AND NONE(State.Dead, State.Debuff))
```

الدوال المساعدة: `make_all` و`make_any` و`make_none` (مع بارامتر `exact` اختياري) و`all_of` و`any_of` و`none_of` و`is_empty()` و`describe()`.

قواعد التقييم:

- **العقدة الفارغة لا تفرض أي شرط.** ورقة بلا Tags، أو combinator بلا أبناء غير فارغين، يتخطاها الأب وتساوي `true` إذا قُيّمت وحدها.
- **الحاوية `null` تتصرف كحاوية فارغة** في كل مستويات التداخل (`NO_TAGS` ينجح و`ALL_TAGS` يفشل).
- التقييم بتمريرة واحدة مع short-circuit وبدون allocations.
- أي `sub_query` يسبب دورة يُرفض عند الإسناد مع `push_error`، كما أن التداخل محدود بـ `MAX_DEPTH = 32` وقت التقييم. الفحص يتم عند الإسناد، فإضافة عنصر دوري داخل مصفوفة موجودة لا يُكتشف إلا عند الوصول لحد العمق أثناء التقييم.

### الثوابت المولَّدة

```
res://addons/gameplay_tags/generated/
├── tags.gd          # class_name Tags
└── tags_ns/         # سكربت لكل namespace
    ├── state.gd
    ├── state_debuff.gd
    └── ...
```

```gdscript
Tags.State                    # سكربت namespace محمَّل مسبقًا
Tags.State.DEAD               # &"State.Dead"
Tags.State.Debuff.SELF        # &"State.Debuff"
Tags.State.Debuff.STUNNED     # &"State.Debuff.Stunned"
```

- السكربت الجذري (`tags.gd`) يعرض ثابتًا لكل namespace في المستوى الأعلى؛ وكل سكربت namespace يعرض الـ namespaces الأبناء كثوابت `preload` والـ Tags الطرفية كثوابت `StringName`. ولأن كل namespace سكربت حقيقي، يحل language server سلاسل مثل `Tags.State.Debuff.` ويقترح `SILENCED` و`STUNNED` و`SELF`.
- يُولَّد `SELF` في كل سكربت namespace عند تفعيل `generate_parent_constants` (الافتراضي)، فيعمل أي مسار أب كـ Tag حتى لو لم يُسجَّل صراحة. وعند تعطيله يُولَّد `SELF` فقط للـ namespaces التي هي نفسها Tags مسجّلة.
- لكل ثابت مولَّد تعليق `##` فيه مسار الـ Tag الكامل، فيظهر في الإكمال التلقائي والتوثيق.
- ثوابت الـ leaf تكتب مقطع الـ Tag بأحرف كبيرة (`Stunned` -> `STUNNED`، `FireDamage` -> `FIREDAMAGE`، `fire_damage` -> `FIRE_DAMAGE`). وأسماء الـ namespace تأخذ شكل PascalCase لكل مقطع (`state_debuff` -> `StateDebuff`). والمُعرّفات التي تتعارض مع class أصلي أو نوع مدمج أو class عام (`class_name`) في المشروع (من قائمة Godot للأصناف العامة) أو اسم الـ class المولَّد أو `SELF` أو مع بعضها تحصل على لاحقة `_Tag` أو `_2` و`_3` وهكذا. ولا يتم فصل camelCase لتبقى الأسماء ثابتة بين الإصدارات.
- توضع سكربتات الـ namespace في `<اسم-المخرَج>_ns/` بجوار السكربت الجذري (`.../generated/tags.gd` -> `.../generated/tags_ns/`).
- لإعادة التوليد يدويًا: **Project > Tools > Regenerate Gameplay Tags Script**.

## الإعدادات

تجدها في **Project Settings > Gameplay Tags > Config** (دون الحاجة لـ Advanced Settings).

| الإعداد | الافتراضي | الوصف |
|---|---|---|
| `registered_tags` | قائمة أمثلة | كل الـ Tags المسجّلة (`PackedStringArray`). التكرارات والنقاط الشاردة تُنظَّف تلقائيًا |
| `generated_script_path` | `res://addons/gameplay_tags/generated/tags.gd` | مكان كتابة السكربت الجذري. يجب أن يبدأ بـ `res://` وينتهي بـ `.gd`؛ وتوضع سكربتات الـ namespace في مجلد `<الاسم>_ns/` مجاور |
| `generate_parent_constants` | `true` | توليد `SELF` للـ namespaces الأب الضمنية أيضًا (الـ namespaces المسجّلة كـ Tags تحصل على `SELF` دائمًا) |
| `generated_class_name` | `Tags` | اسم الـ class للسكربت الجذري المولَّد. غيّره إذا كان في مشروعك class باسم `Tags` |
| `redirects` | `{}` | خريطة `"الاسم القديم": "الاسم الجديد"` تُطبَّق عند تحميل البيانات المتسلسلة |
| `tag_comments` | `{}` | خريطة توثيق `"الاسم": "التعليق"`؛ تُعرض التعليقات في توثيق `##` المولَّد والإكمال التلقائي |
| `tag_sources` | `[]` | مسارات مصادر Tags خارجية للقراءة فقط (`.json` و`.csv` و`.tres`/`.res`). تُضاف Tagsها إلى الشجرة المسجّلة بترتيب المصادر، وتعليقات المشروع تتغلب على تعليقات المصدر. والـ Tags المعرَّفة في المصادر للقراءة فقط في المنتقي، وتتجاوز الفهرسة ملفات المصادر |
| `strict_validation` | `false` | عند التفعيل ترفض الحاويات أي Tag غير موجود في الشجرة المسجّلة (الأسماء الأب الضمنية ما زالت تُحسب) |

**الأمان والملكية:** المولِّد لا يكتب فوق ولا يحذف أي ملف لا يبدأ بالسطر `# AUTO-GENERATED FILE - DO NOT EDIT MANUALLY`، لذا لن يتلف مسار خاطئ أحد سكربتاتك. وتُستبدل الملفات المولَّدة ذريًا (ملف مؤقت + إعادة تسمية مع نسخة احتياطية تبقى حتى نجاح الاستبدال). وتُحذف سكربتات الـ namespace القديمة في `<الاسم>_ns/` (الملفات التي تحمل الترويسة المولَّدة ولم تعد ضمن شجرة الـ Tags) مع ملفات `.uid` المرافقة لها. أما الملفات بلا الترويسة فتُترك كما هي.

قواعد التسمية: أجزاء مفصولة بنقطة (`Category.Sub.Leaf`) من أحرف ASCII وأرقام وشرطات سفلية. أي شيء آخر يعطي تحذيرًا ويُحذف من اسم الثابت المولَّد. النقاط الزائدة أو المكررة والمسافات الطرفية تُنظَّف تلقائيًا.

## إعادة التوليد وفحص الانحراف في CI

- يفحص البلاجين الملفات المولَّدة عند بدء التشغيل، ويعيد التوليد مؤجلًا عند تغيّر Project Settings، ويعيد الفحص عند تغيّر نظام ملفات المحرر. وإذا حُذف سكربت namespace مولَّد (مثلًا من لوحة FileSystem) أو عُدّل ملف مولَّد أو أصبح قديمًا، يُعاد إنشاؤه أو إصلاحه دون إعادة تشغيل المحرر.
- تشمل بصمة حالة إعادة التوليد الـ Tags المسجّلة ومسار المخرَج وخيار ثوابت الأب واسم الـ class و`CODEGEN_VERSION` (حاليًا `4`). ولا يتخطى البلاجين إعادة الكتابة إلا إذا تطابقت البصمة وكان كل ملف متوقع مطابقًا للقرص تمامًا مع عدم وجود سكربتات namespace قديمة.
- استخدم **Project > Tools > Regenerate Gameplay Tags Script** لفرض إعادة الكتابة.
- للـ CI الخاص بمشروعك شغّل:
  ```bash
  godot --headless --path . --import
  godot --headless --path . --script res://addons/gameplay_tags/codegen/gameplay_tag_codegen_cli.gd -- --check
  ```
  يبني الأمر الأول كاش الاستيراد والأصناف العامة في Godot في نسخة نظيفة من المشروع حتى تتجنب الأسماء المولَّدة أصناف `class_name` العامة في المشروع باستمرار. ويخرج الفحص بالرمز `0` عندما تطابق السكربتات الجذرية والـ namespace القرص، وبالرمز `1` عند وجود ملفات ناقصة أو معدَّلة أو قديمة أو إعدادات مشروع غير صالحة (مع طباعة القوائم المتأثرة)، وبالرمز `2` عند غياب `--check`. ولا يكتب أو يحذف أي ملف. احفظ الملفات المولَّدة (`tags.gd` و`tags_ns/`) في المستودع لتتطابق مع الـ CI والنسخ الجديدة. شغّل الأمرين من جذر المشروع (مثلًا كسطرَي `run:` في مهمة CI).

## إعادة تسمية الـ Tags بأمان (Redirects)

هناك آليتان متكاملتان:

1. **Rename** في المنتقي (انظر قسم فهرسة الاستخدامات وإعادة التسمية والحذف) يعيد كتابة المراجع المباشرة ويحدّث `registered_tags` ويسجّل Redirects.
2. جدول **Redirects** يُطبَّق وقت التشغيل عند تحميل البيانات المتسلسلة، فتبقى المشاهد والإعدادات المحفوظة والـ payloads الشبكية القديمة محوّلة إلى الأسماء الجديدة.

تغيير اسم Tag في `registered_tags` يدويًا لا يغيّر المشاهد و`.tres` المحفوظة. أضف redirect ليستمر عمل البيانات القديمة:

```
redirects = { "State.Stunned": "State.Debuff.Stunned" }
```

تُطبَّق الـ Redirects على **البيانات المتسلسلة** فقط:

- `initial_tags` عند التحميل أو الإسناد.
- `apply_packed_array()` (الشبكة والحفظ).

ولا تُطبَّق عمدًا على `has_tag()` و`add_tag()` لأنهما مسار ساخن (hot path). حدّث كودك إلى ثوابت `Tags.*` الجديدة. الـ Tags القديمة في الـ Inspector تظهر باللون البرتقالي حتى تحدّثها. الـ Redirects تحل الأسماء وقت التحميل فقط ولا تعيد كتابة ملفات `.tscn` / `.tres` على القرص بنفسها. وتُتبع السلاسل حتى `MAX_REDIRECT_HOPS = 8`؛ وعند تجاوزها أو اكتشاف دورة يُطلق تحذير ويُترك الاسم كما هو.

## الشبكة والحفظ

```gdscript
# المُرسِل
var payload: PackedStringArray = tags.to_packed_array()

# المستقبِل
tags.apply_packed_array(payload)   # الإشارات تُرسل للفروقات الفعلية فقط
```

عنصر واحد لكل Tag مميز، والـ payload مرتب لاستقرار المزامنة. والـ Stacks فوق 1 تُكتب بالشكل `"Tag*N"`:

```
["State.Debuff.Stunned*3", "State.Dead"]
```

- حجم الـ payload لم يعد يزيد مع عدد الـ Stacks.
- الصيغة القديمة (تكرار الاسم بعدد الـ Stacks) ما زالت مقبولة.
- عدد الـ Stacks محدود بـ `MAX_STACK_COUNT = 1,000,000` للحماية من الـ payloads التالفة.

إذا نسخت فهارس الشبكة من `GameplayTagRegistry` بدل أسماء الـ Tags، فقارن `GameplayTagRegistry.get_net_fingerprint()` أثناء المصافحة وارفض جداول الـ Tags غير المتطابقة بنفسك: فـ `to_packed_array()` و`apply_packed_array()` تحملان أسماء الـ Tags لا فهارس الشبكة، لذا لا تفحص الحاوية البصمة عنك.

## السجل وقت اللعب (`GameplayTagRegistry`)

`GameplayTagRegistry` أداة ثابتة (`class_name GameplayTagRegistry` ولا حاجة إلى autoload) تملك شجرة الـ Tags المبنية من Tags المشروع والمصادر الخارجية. تحاكي الأجزاء التي يحتاجها هذا البلاجين من `UGameplayTagsManager` في Unreal:

```gdscript
var tag := GameplayTagRegistry.request_tag(&"State.Debuff.Stunned")
if GameplayTagRegistry.is_registered(tag):
	print(GameplayTagRegistry.get_parent_tags(tag))   # [&"State", &"State.Debuff"]
	print(GameplayTagRegistry.get_child_tags(&"State.Debuff"))
	print(GameplayTagRegistry.get_tag_comment(tag))
```

الدوال الأساسية:

| الدالة | الوصف |
|---|---|
| `request_tag(tag, error_if_not_found = false)` | ترجع الـ Tag إن كان مسجّلًا وإلا `&""` (مع `push_error` اختياري) |
| `is_registered(tag, include_parents = true)` / `is_explicit_tag(tag)` | فحوصات العضوية؛ الأسماء الأب الضمنية تُحسب عند `include_parents = true` |
| `get_parent_tags(tag)` / `get_direct_parent(tag)` | الأسلاف الصحيحة (الجذر أولًا) / الأب المباشر |
| `get_child_tags(tag, recursive = true)` / `get_root_tags()` | الأبناء المباشرون أو كل الأحفاد / الـ namespaces في المستوى الأعلى |
| `get_tag_comment(tag)` / `get_tag_source(tag)` | التعليق التوثيقي / `"project"` أو مسار المصدر |
| `get_all_tags(include_parents = true)` / `get_explicit_tags()` | قوائم الـ Tags مرتبة |
| `get_net_tags()` / `get_net_index(tag)` / `get_tag_at_net_index(i)` / `get_net_fingerprint()` | جدول فهارس شبكي حتمي وبصمة 32 بت له؛ قارن البصمة في كود الشبكة الخاص بك وارفض عدم التطابق قبل فكّ فهارس الشبكة |
| `register_tag(tag, comment = "")` / `unregister_tag(tag)` / `is_runtime_tag(tag)` | تسجيل في الذاكرة للجلسة الحالية فقط (لا يُكتب شيء في ProjectSettings) |

يُعاد تحميل السجل تلقائيًا بعد أي استدعاء لـ `GameplayTagSettings.invalidate_cache()` (بلاجين المحرر يفعل ذلك عند تغيّر Project Settings أو ملفات مصادر الـ Tags). وفي النسخ المُصدَّرة يقرأ إعدادات المشروع المحفوظة وقت البناء؛ أدرج ملفات مصادر الـ Tags الخارجية في فلتر التصدير.

### التحقق الصارم

عند تفعيل `strict_validation` يرفض `GameplayTagContainer` أي Tag غير موجود في الشجرة المسجّلة (الأسماء الأب الضمنية ما زالت تُحسب كمسجّلة):

```gdscript
# strict_validation = true
tags.add_tag(&"State.Debuff.Stunned")   # true  (مسجّل)
tags.add_tag(&"Totally.Unregistered")   # false (مرفوض)
tags.add_tag(&"State.Debuff")           # true  (أب ضمني يُحسب كمسجّل)
```

هذا يلتقط الأخطاء الإملائية في بيانات الحفظ والـ payloads الشبكية من مصدرها. ومع إيقاف الإعداد (الافتراضي) لا تحتاج الـ Tags إلا إلى صيغة نقاط صالحة.

يمر التحقق عبر `GameplayTagRegistry.is_allowed_in_container()` الذي يخزّن مؤقتًا نتيجة الصيغة والعضوية لكل Tag حتى يُبطَل السجل (`GameplayTagSettings.invalidate_cache()` أو `register_tag()` أو `unregister_tag()`).

### تعليقات الـ Tags والمصادر الخارجية

اضبط `tag_comments` لتوثيق الـ Tags — بما فيها الأسماء الأب الضمنية:

```
gameplay_tags/config/tag_comments = { "State.Debuff.Stunned": "Cannot act for the duration." }
```

تُعرض التعليقات في توثيق `##` المولَّد (codegen v4) فتظهر في الإكمال التلقائي.

لتحميل Tags من ملفات خارجية أضف مساراتها إلى `tag_sources`. الصيغ المدعومة:

- **`.json`** — مصفوفة كائنات `{"tag": "...", "comment": "..."}`، أو خريطة `{ "tag": "comment" }`، أو مصفوفة نصوص بسيطة.
- **`.csv`** — Tag واحد لكل صف، مع عمود ثانٍ اختياري للتعليق؛ ويُتخطى صف الترويسة `tag`.
- **`.tres` / `.res`** — مورد `GameplayTagTable` بقاموس `tags: { tag: comment }`:

```gdscript
var table := GameplayTagTable.new()
table.tags = {
	"State.Debuff.Burning": "Damage over time applied by fire abilities.",
}
ResourceSaver.save(table, "res://gameplay_tags/buffs.tres")
```

Tags المشروع تأتي أولًا؛ والتعليق غير الفارغ في المشروع يتغلب على تعليق المصدر لنفس الـ Tag. أخطاء تحميل المصدر غير المميتة متاحة عبر `GameplayTagSettings.get_source_errors()`. وتتيح `GameplayTagSettings.is_source_tag(tag)` و`get_source_defined_tags()` و`get_external_tag_source(tag)` (التي ترجع مسار المصدر المعرِّف حتى عند وجود Tag مشروع بالاسم نفسه) للأدوات معرفة مصدر الـ Tags.

الـ Tags المحمَّلة من مصادر خارجية للقراءة فقط في المنتقي: ترفض **Rename** و**Delete** أي عائلة Tag تحتوي Tagًا معرَّفًا في مصدر وتسمّي ملف المصدر المعرِّف في سطر الحالة. وتتجاوز الفهرسة ملفات المصادر المُعدَّة، ولا تُعدَّل أو تُحفظ إلا الـ Tags المخزّنة في `registered_tags`. وما زال بإمكانك إضافة Tags مشروع تحت namespace مصدر.

## ملاحظات الأداء

- تخزّن الحاويات الـ Tags الصريحة النشطة فقط (`_tags`) والـ Tags الأب الضمنية منزوعة التكرار (`_parent_tags`). أما عدّادات الـ Stacks الأكبر من 1 فتعيش في قاموس `_counts` متفرّق (sparse)، فلا تكلّف الـ Tags ذات الـ Stack الواحد أي مدخل إضافي.
- `has_tag` / `has_tag_exact` فحصان على المصفوفات بلا حجز ذاكرة؛ `has_tag` تفحص الـ Tags النشطة والـ Tags الأب الضمنية. مع عشرات أو مئات الـ Tags النشطة في الحاوية عادةً تكون هذه الفحوصات رخيصة جدًا؛ فلا يوجد كاش أسلاف عام ولا قاموس أسلاف لكل حاوية (على غرار `FGameplayTagContainer` في Unreal).
- `add_tag` / `remove_tag` تضيف أو تحذف الـ Tag المتأثر فقط، وتعيد حساب الأب الضمني عند حذف Tags صريحة.
- تقييم الاستعلامات بتمريرة واحدة مع short-circuit وخطي في حجم شجرة الاستعلام.
- الذاكرة: عنصر لكل Tag صريح نشط وآخر لكل أب ضمني مميز، ولا يُضاف مدخل قاموس إضافي إلا عندما يكون للـ Tag أكثر من Stack واحد.
- تبقى `GameplayTagContainer.clear_ancestor_cache()` دالة بلا تأثير للتوافق الخلفي.
- تخزّن `GameplayTagRegistry.is_allowed_in_container()` نتائج التحقق مؤقتًا لكل Tag حتى يُبطَل السجل أو يُسجَّل/يُلغَ تسجيل Tag وقت التشغيل، فتتجنب تعديلات الحاوية المتكررة إعادةَ فحوصات الصيغة والعضوية الصارمة.

## حل المشاكل

| المشكلة | السبب والحل |
|---|---|
| لا يظهر `Tags` في الـ autocomplete | **Project > Tools > Regenerate Gameplay Tags Script** ثم أعد تحميل المشروع (أو تحقق من **Project Settings > Gameplay Tags**) |
| `Refusing to overwrite ...` | الملف في `generated_script_path` أو في مجلد الـ namespace لم يولّده البلاجين. غيّر المسار أو احذف الملف |
| يوجد class باسم `Tags` في مشروعي | غيّر `generated_class_name` |
| فحص CI `--check` يفشل بملفات ناقصة أو معدَّلة أو قديمة | شغّل البلاجين في المحرر أو **Project > Tools > Regenerate Gameplay Tags Script**، ثم احفظ الملفات المولَّدة `generated/tags.gd` و`generated/tags_ns/` |
| ملف محذوف من `generated/tags_ns/` يعود للظهور | هذا مقصود: تُعالَج سكربتات الـ namespace المولَّدة تلقائيًا عند تغيّر نظام ملفات المحرر. عدّل الـ Tags من Project Settings بدل تحرير الملفات المولَّدة |
| كل الأعداء يتشاركون نفس الـ Tags | الحاويات *Local to Scene* افتراضيًا. للمشاركة المقصودة أنشئ الحاوية في الكود واضبط `resource_local_to_scene = false` (إسناد نفس الـ Resource لخاصيتين يشاركه بينهما) |
| Tag برتقالي في الـ Inspector | غير موجود في `registered_tags`. سجّله من خانة **New tag** أو صحّح الاسم |
| إعادة التسمية لم تحدّث الكود | تُعاد كتابة الثوابت المولَّدة المباشرة ونصوص الـ Tags المقتبسة الدقيقة في ملفات المشروع فقط؛ أما `res://addons/` وملفات مصادر الـ Tags المُعدَّة والأسماء المبنية ديناميكيًا والـ aliases المحلية فيجب تحديثها يدويًا. استخدم **Find Usages...** لرؤية ما تكتشفه الفهرسة |
| زر Delete معطَّل في النافذة | عائلة الـ Tag ما زالت لها مراجع في ملفات المشروع. أعد تسمية الـ Tag لإعادة كتابة المراجع المباشرة، أو حدّث/احذف المراجع يدويًا أولًا |
| رفض إعادة التسمية أو الحذف Tagًا من مصدر خارجي | الـ Tag أو أحد أبنائه في عائلته معرَّف في ملف مدرج في `tag_sources`. Tags المصادر للقراءة فقط في المنتقي؛ عدّل ملف المصدر بدلًا من ذلك. يسمّي سطر الحالة الملف |
| المراجع في بلاجين آخر أو في ملف مصدر Tag لا تُحصى | تتجاوز فهرسة الاستخدامات كل `res://addons/` وملفات مصادر الـ Tags المُعدَّة. حدّث تلك المراجع يدويًا |
| اختفى `sub_query` | كان سيسبب دورة. راجع رسالة `push_error` |

## قيود معروفة

- Tags فقط. لا توجد في هذا البلاجين Gameplay Effects ولا Cooldowns ولا Attributes.
- الـ Redirects تحل الأسماء وقت التحميل ولا تعيد كتابة ملفات `.tscn` / `.tres` على القرص (استخدم **Rename** في المنتقي لإعادة كتابة المراجع المباشرة في المشروع).
- لا تغيّر **Rename** و**Delete** إلا الـ Tags المخزّنة في `registered_tags` (Project Settings)؛ أما Tags المصادر الخارجية فللقراءة فقط في المنتقي ويجب تعديلها في ملف المصدر.
- فهرسة الاستخدامات نحوية: تُحصي وتعيد كتابة تعبيرات الثوابت المولَّدة المباشرة ونصوص الـ Tags المقتبسة الدقيقة (بما فيها Tags الجذر المكوّنة من مقطع واحد) فقط، وأي نص مقتبس يطابق اسم Tag مسجّل يُعامل كمرجع. الأسماء المبنية ديناميكيًا والـ aliases المحلية والملفات بامتدادات غير مدعومة و`res://addons/` وملفات مصادر الـ Tags المُعدَّة والمجلدات المتجاوزة والملفات الأكبر من 16 ميجابايت غير مشمولة. والفحوصات تُنفَّذ عند الطلب وتقرأ الملفات المطابقة من القرص في كل مرة.
- الحاويات *Local to Scene* افتراضيًا، والمشاركة المقصودة تحتاج سطر كود (انظر حل المشاكل).

## المساهمة

الـ Issues والـ Pull Requests مرحّب بها. يرجى إبقاء كل شيء داخل `addons/gameplay_tags/`، وتوثيق الأعضاء العامة بتعليقات `##`، وتشغيل أمر CLI `--check` في مشروع Godot يستخدم البلاجين عند تعديل التوليد، وشرح كيف اختبرت التعديل. قبل فتح Pull Request شغّل اختبارات الانحدار بلا واجهة عبر `godot --headless --path . --script res://tests/run_tests.gd`؛ راجع `tests/README.md` للحالات المغطاة.

## سجل التغييرات

سجل التغييرات الكامل في ملف [`CHANGELOG.ar.md`](CHANGELOG.ar.md) (وانظر أيضًا [English](CHANGELOG.md)).

## الترخيص

[MIT](LICENSE) © 2026 Muhammad Elanany
