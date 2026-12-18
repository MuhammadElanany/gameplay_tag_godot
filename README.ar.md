# Gameplay Tags لمحرك Godot

[![Godot 4.4+](https://img.shields.io/badge/Godot-4.4%2B-478cbf?logo=godotengine&logoColor=white)](https://godotengine.org)
[![License: MIT](https://img.shields.io/github/license/MohammedElenany/gameplay_tag_godot)](LICENSE)
[![Version](https://img.shields.io/badge/version-1.3.0-blue)](addons/gameplay_tags/plugin.cfg)

[English](README.md) | **العربية**

نظام **Gameplay Tags** هرمي لـ Godot 4 مبني على فكرة الـ Tags في Gameplay Ability System (GAS) الخاص بـ Unreal Engine. استخدمه بدل الـ Booleans المتناثرة والـ Node Groups المسطّحة لتمثيل:

| النوع | مثال |
|---|---|
| الحالات | `State.Debuff.Stunned` |
| القدرات | `Ability.Magic.Fireball` |
| أنواع الضرر | `Damage.Element.Fire` |
| الشروط المعقدة | `AND` / `OR` / `NOT` عبر `GameplayTagQuery` |

تُدار الـ Tags مركزيًا من **Project Settings**، وتُختار من شجرة داخل **Inspector**، وتُولَّد تلقائيًا كثوابت GDScript (`Tags.STATE_DEBUFF_STUNNED`) بحيث يتحول الخطأ الإملائي إلى خطأ يظهر مباشرة بدل أن يمر بصمت.

## المميزات

- **بحث هرمي وتام بتعقيد O(1).** `has_tag(&"State.Debuff")` تطابق `State.Debuff.Stunned`. فهرس داخلي للأسلاف يعني لا حلقات تكرار ولا نصوص مؤقتة أثناء اللعب.
- **عدّاد تراكمي (Stacks).** إذا طبّق مصدران `State.Debuff.Stunned` وانتهى أحدهما، يبقى الـ Tag نشطًا حتى يزيله المصدر الثاني.
- **استعلامات قابلة للتركيب.** `GameplayTagQuery` تدعم `ALL` / `ANY` / `NONE` (هرمية أو تامة) مع `AND` / `OR` / `NOR` المتداخلة، وتُقيَّم بتمريرة واحدة مع short-circuit وبدون allocations. الدورات مرفوضة.
- **ثوابت آمنة من الأخطاء.** ملف `tags.gd` يُولَّد من Project Settings شاملًا الـ Tags الأب، ولا يحتاج Autoload.
- **تكامل مع الـ Inspector.** منتقٍ شجري يُبنى عند أول ضغطة لـ `GameplayTagContainer` و`Array[StringName]` و`StringName` مفرد و`GameplayTagQuery`، مع بحث، وإضافة Tag جديد من القائمة نفسها، وتمييز الـ Tags غير المسجّلة، ودعم Undo/Redo تلقائي.
- **إشارات تفاعلية.** `tag_added` و`tag_removed` و`tag_count_changed` و`tags_changed`، بالإضافة إلى `gameplay_event` للأحداث اللحظية غير المخزّنة.
- **مناسب للشبكة والحفظ.** صيغة مدمجة عبر `PackedStringArray` (`"Tag*N"`)، و`apply_packed_array()` تطلق الإشارات للفروقات الفعلية فقط.
- **إعادة تسمية آمنة.** جدول Redirects يحوّل الأسماء القديمة إلى الجديدة عند تحميل البيانات المتسلسلة.
- **توثيق داخل المحرر.** كل عضو عام له تعليقات `##` تظهر في مساعدة F1.

## المتطلبات

- **Godot 4.4 أو أحدث** (الكود يستخدم الـ typed dictionaries).

## التثبيت

1. حمّل المستودع (**Code > Download ZIP**) أو استنسخه:
   ```bash
   git clone https://github.com/MohammedElenany/gameplay_tag_godot.git
   ```
2. انسخ المجلد `addons/gameplay_tags` إلى مجلد `addons` في مشروعك. يجب أن يبقى المسار `res://addons/gameplay_tags/` لأن الملفات تستدعي بعضها بـ `preload` عبر هذا المسار.
3. أعد تحميل المشروع (**Project > Reload Current Project**).
4. فعّل **Gameplay Tags Editor** من **Project Settings > Plugins**.

عند التفعيل لأول مرة يُولِّد البلاجين الملف `res://addons/gameplay_tags/tags.gd` ويسجّل إعداداته تحت **Project Settings > Gameplay Tags > Config**.

```
res://addons/gameplay_tags/
├── gameplay_tag_container.gd   # الحالة وقت اللعب
├── gameplay_tag_query.gd       # استعلامات AND / OR / NOT
├── gameplay_tag_settings.gd    # مسارات الإعدادات والتنظيف والـ Redirects
├── plugin.cfg
├── plugin.gd                   # الإعدادات وتوليد tags.gd
├── tag_inspector_plugin.gd     # يربط الـ Inspector بالمنتقيات
├── tag_editor_property.gd      # واجهة المنتقي
├── LICENSE
└── tags.gd                     # يُولَّد تلقائيًا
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
	tags.add_tag(Tags.STATE_DEBUFF_STUNNED)
	await get_tree().create_timer(duration).timeout
	tags.remove_tag(Tags.STATE_DEBUFF_STUNNED)

func try_cast() -> void:
	if tags.has_tag(Tags.STATE_DEBUFF):          # أي Debuff (مطابقة هرمية)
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
		print("Hit for ", payload["damage"]))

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
| `@export var q: GameplayTagQuery` | محرر الاستعلام (يعرض `tags` أو `sub_queries` حسب النوع) |

تفاصيل المنتقي:

- تُبنى الشجرة عند أول ضغطة فقط، وتُطوى على الاختيار الحالي.
- البحث يغيّر الظهور فقط دون إعادة بناء الشجرة.
- اكتب اسمًا في خانة **New tag** أسفل القائمة لتسجيله في Project Settings (يُحفظ فورًا).
- الـ Tags غير المسجّلة (أخطاء إملائية أو أسماء قديمة) تظهر باللون **البرتقالي** مع tooltip.
- تُفتح القائمة إلى الأعلى إذا لم يوجد مكان أسفل الزر.

المنتقي يدعم خصائص `StringName` و`Array[StringName]` فقط (وليس `String` أو `PackedStringArray`).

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

ترتيب الإشارات للتغيير الواحد: `tag_added` / `tag_removed` ثم `tag_count_changed` ثم `tags_changed`. تُحدَّث كل الحالة الداخلية **قبل** أول إشارة، فأي دالة مستقبِلة ترى حاوية متسقة. وينطبق هذا على `clear()` و`apply_packed_array()` و`initial_tags` أيضًا.

**الدوال**

| الدالة | الوصف |
|---|---|
| `add_tag(tag, count = 1)` / `add_tags(tags)` | إضافة Stacks |
| `remove_tag(tag, force_remove_all = false)` / `remove_tags(tags, force_remove_all = false)` | إزالة Stack واحد أو كلها |
| `set_tag_count(tag, count)` | ضبط العدّاد بالضبط (القيمة `<= 0` تزيل الـ Tag) |
| `has_tag(tag)` | O(1)، هرمية |
| `has_tag_exact(tag)` | O(1)، تامة |
| `has_any(tags)` / `has_all(tags)` | هرمية على قائمة |
| `has_any_exact(tags)` / `has_all_exact(tags)` | تامة على قائمة |
| `get_tag_count(tag)` | عدّاد الـ Tag نفسه |
| `get_hierarchical_tag_count(tag)` | مجموع Stacks الـ Tag وكل أبنائه |
| `matches_query(query)` | تقييم `GameplayTagQuery` (`null` ترجع `true`) |
| `send_event(tag, payload = null)` | إرسال حدث لحظي |
| `get_all_tags()` | كل الـ Tags النشطة |
| `is_empty()` / `clear()` | |
| `create_runtime_copy()` | نسخة مستقلة (الـ Tags الأولية والـ Stacks الحالية) |
| `to_packed_array()` / `apply_packed_array(arr)` | تسلسل للشبكة أو الحفظ |
| `get_debug_string()` | نص لشاشات الـ Debug |
| `static clear_ancestor_cache()` | تفريغ كاش الأسلاف (نادرًا ما تحتاجه) |

الحقل `initial_tags` هو القالب الذي يُطبَّق عند التحميل. إسناد مصفوفة جديدة يعيد الحاوية إلى هذا القالب ويطلق إشارات الفروقات، أما الإضافة إلى المصفوفة الحالية في مكانها فلا تحدّث الحالة وقت التشغيل.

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
	GameplayTagQuery.make_all([Tags.STATE_COMBAT]),
	GameplayTagQuery.make_any([Tags.ABILITY_MAGIC_FIREBALL, &"Ability.Magic.IceBolt"]),
	GameplayTagQuery.make_none([Tags.STATE_DEAD, Tags.STATE_DEBUFF]),
])

print(can_cast.describe())
# (ALL(State.Combat) AND ANY(Ability.Magic.Fireball, Ability.Magic.IceBolt) AND NONE(State.Dead, State.Debuff))
```

الدوال المساعدة: `make_all` و`make_any` و`make_none` (مع بارامتر `exact` اختياري) و`all_of` و`any_of` و`none_of` و`describe()`.

قواعد التقييم:

- **العقدة الفارغة لا تفرض أي شرط.** ورقة بلا Tags، أو combinator بلا أبناء غير فارغين، يتخطاها الأب وتساوي `true` إذا قُيّمت وحدها.
- **الحاوية `null` تتصرف كحاوية فارغة** في كل مستويات التداخل (`NO_TAGS` ينجح و`ALL_TAGS` يفشل).
- التقييم بتمريرة واحدة مع short-circuit وبدون allocations.
- أي `sub_query` يسبب دورة يُرفض عند الإسناد مع `push_error`، كما أن التداخل محدود بـ `MAX_DEPTH = 32` وقت التقييم. الفحص يتم عند الإسناد، فإضافة عنصر دوري داخل مصفوفة موجودة لا يُكتشف إلا عند الوصول لحد العمق أثناء التقييم.

### الثوابت المولَّدة

```gdscript
Tags.STATE                    # &"State"           (عند تفعيل ثوابت الأب)
Tags.STATE_DEBUFF             # &"State.Debuff"
Tags.STATE_DEBUFF_STUNNED     # &"State.Debuff.Stunned"
```

- لكل ثابت تعليق `##` فيه الاسم الكامل للـ Tag، فيظهر في الـ autocomplete.
- اسم الثابت هو أحرف وأرقام الـ Tag بحروف كبيرة مفصولة بـ `_`. عند التعارض يُضاف `_2` و`_3` وهكذا.
- لا يتم فصل CamelCase: `State.FireDamage` تصبح `STATE_FIREDAMAGE`، وذلك لتبقى الأسماء ثابتة بين الإصدارات.
- لإعادة التوليد يدويًا: **Project > Tools > Regenerate Gameplay Tags Script**.

## الإعدادات

تجدها في **Project Settings > Gameplay Tags > Config** (دون الحاجة لـ Advanced Settings).

| الإعداد | الافتراضي | الوصف |
|---|---|---|
| `registered_tags` | قائمة أمثلة | كل الـ Tags المسجّلة (`PackedStringArray`) |
| `generated_script_path` | `res://addons/gameplay_tags/tags.gd` | مكان كتابة الثوابت. يجب أن يبدأ بـ `res://` وينتهي بـ `.gd` |
| `generate_parent_constants` | `true` | توليد ثوابت للـ Tags الأب أيضًا |
| `generated_class_name` | `Tags` | اسم الـ class المولَّد. غيّره إذا كان في مشروعك class بنفس الاسم |
| `redirects` | `{}` | خريطة `"الاسم القديم": "الاسم الجديد"` تُطبَّق عند تحميل البيانات المتسلسلة |

**المولِّد لا يكتب فوق أي ملف لا يبدأ بالسطر `# AUTO-GENERATED FILE - DO NOT EDIT MANUALLY`**، لذا لن يتلف مسار خاطئ أحد سكربتاتك.

قواعد التسمية: أجزاء مفصولة بنقطة (`Category.Sub.Leaf`) من أحرف ASCII وأرقام وشرطات سفلية. أي شيء آخر يعطي تحذيرًا ويُحذف من اسم الثابت المولَّد. النقاط الزائدة أو المكررة والمسافات الطرفية تُنظَّف تلقائيًا.

## إعادة تسمية الـ Tags بأمان (Redirects)

تغيير اسم Tag في `registered_tags` لا يغيّر المشاهد و`.tres` المحفوظة. أضف redirect ليستمر عمل البيانات القديمة:

```
redirects = { "State.Stunned": "State.Debuff.Stunned" }
```

تُطبَّق الـ Redirects على **البيانات المتسلسلة** فقط:

- `initial_tags` عند التحميل أو الإسناد.
- `apply_packed_array()` (الشبكة والحفظ).

ولا تُطبَّق عمدًا على `has_tag()` و`add_tag()` لأنهما مسار ساخن (hot path). حدّث كودك إلى ثوابت `Tags.*` الجديدة. الـ Tags القديمة في الـ Inspector تظهر باللون البرتقالي حتى تحدّثها. الـ Redirects تحل الأسماء وقت التحميل فقط ولا تعيد كتابة ملفات `.tscn` / `.tres` على القرص.

## الشبكة والحفظ

```gdscript
# المُرسِل
var payload: PackedStringArray = tags.to_packed_array()

# المستقبِل
tags.apply_packed_array(payload)   # الإشارات تُرسل للفروقات الفعلية فقط
```

عنصر واحد لكل Tag مميز، والـ Stacks فوق 1 تُكتب بالشكل `"Tag*N"`:

```
["State.Debuff.Stunned*3", "State.Dead"]
```

- حجم الـ payload لم يعد يزيد مع عدد الـ Stacks.
- الصيغة القديمة (تكرار الاسم بعدد الـ Stacks) ما زالت مقبولة.
- عدد الـ Stacks محدود بـ `MAX_STACK_COUNT = 1,000,000` للحماية من الـ payloads التالفة.

## ملاحظات الأداء

- `has_tag` و`has_tag_exact` ودوال `has_*` كلها O(1) دون إنشاء نصوص.
- `add_tag` / `remove_tag` تستخدم كاش أسلاف ثابتًا يُحسب مرة واحدة لكل Tag مميز، فلا يوجد عمل على النصوص بعد أول استخدام للـ Tag.
- تقييم الاستعلامات خطي في حجم شجرة الاستعلام.
- الذاكرة: كل Tag عميق (`A.B.C.D`) يخزّن عدّادًا لكل أب. هذا ممتاز لعشرات أو مئات الـ Tags للكائن الواحد، لكنه غير مثالي لآلاف الـ Tags العميقة لكل كائن.
- كاش الأسلاف static ومشترك بين كل الحاويات ويكبر بعدد الـ Tags المميزة. إذا كنت تولّد عددًا ضخمًا من الـ Tags لمرة واحدة أثناء اللعب فاستدعِ `GameplayTagContainer.clear_ancestor_cache()` من وقت لآخر.

## حل المشاكل

| المشكلة | السبب والحل |
|---|---|
| لا يظهر `Tags` في الـ autocomplete | **Project > Tools > Regenerate Gameplay Tags Script** ثم أعد تحميل المشروع |
| `Refusing to overwrite ...` | الملف في `generated_script_path` لم يولّده البلاجين. غيّر المسار أو احذف الملف |
| يوجد class باسم `Tags` في مشروعي | غيّر `generated_class_name` |
| كل الأعداء يتشاركون نفس الـ Tags | الحاويات *Local to Scene* افتراضيًا. للمشاركة المقصودة أنشئ الحاوية في الكود واضبط `resource_local_to_scene = false` |
| Tag برتقالي في الـ Inspector | غير موجود في `registered_tags`. سجّله من خانة **New tag** أو صحّح الاسم |
| اختفى `sub_query` | كان سيسبب دورة. راجع رسالة `push_error` |
| خطأ cyclic reference بين `GameplayTagContainer` و`GameplayTagQuery` | غيّر نوع بارامتر `matches_query` في الحاوية إلى `Resource` واستدعِ `query.call("matches", self)` |

## قيود معروفة

- Tags فقط. لا توجد في هذا البلاجين Gameplay Effects ولا Cooldowns ولا Attributes.
- الـ Redirects تحل الأسماء وقت التحميل ولا تعيد كتابة الملفات على القرص.
- يمكن إضافة Tags من المنتقي، لكن إعادة التسمية أو الحذف من الواجهة غير مدعومة بعد؛ عدّل `registered_tags` مباشرة.
- الحاويات *Local to Scene* افتراضيًا، والمشاركة المقصودة تحتاج سطر كود (انظر حل المشاكل).

## المساهمة

الـ Issues والـ Pull Requests مرحّب بها. يرجى إبقاء كل شيء داخل `addons/gameplay_tags/`، وتوثيق الأعضاء العامة بتعليقات `##`، وشرح كيف اختبرت التعديل.

## سجل التغييرات

### 1.3.0

**الحاوية (Container)**
- كاش أسلاف ثابت: `add_tag` / `remove_tag` لا تحجز ذاكرة بعد أول استخدام للـ Tag.
- إشارة جديدة `tag_count_changed(tag, old, new)` ودالة `set_tag_count()`.
- الإشارات تُرسل **بعد** اكتمال تحديث الحالة (`apply_packed_array` و`clear` و`initial_tags`).
- `initial_tags` تطلق إشارات الفروقات بدل إعادة ضبط الحالة بصمت.
- صيغة شبكة مدمجة `"Tag*N"` (مع قبول الصيغة القديمة) وحد أقصى للـ Stacks.
- *Local to Scene* افتراضيًا.
- نوع `matches_query` صار `GameplayTagQuery`، وأُضيفت `_to_string()`.
- دعم الـ Redirects عند التحميل.

**الاستعلامات (Query)**
- تقييم بتمريرة واحدة (كان تكرار `is_empty()` يجعله تربيعيًا مع العمق).
- حماية من الدورات (رفض عند الإسناد وحد للعمق).
- الحاوية `null` تتصرف كحاوية فارغة في كل المستويات.
- دوال `make_*` تنسخ المصفوفات بدل مشاركتها.
- دالة `describe()`، وإخفاء `tags` / `sub_queries` في الـ Inspector حسب النوع.

**البلاجين والمحرر**
- ملف `gameplay_tag_settings.gd` مشترك (لا تكرار لمسارات الإعدادات).
- الإعدادات ظاهرة دون Advanced Settings.
- المولِّد لا يكتب فوق ملفات لم ينشئها، ويتحقق من مسار الملف واسم الـ class.
- إعدادات جديدة: `generated_class_name` و`redirects`.
- ثوابت مولَّدة بتعليقات `##`، وتحذيرات للأحرف غير المدعومة.
- المنتقي: إضافة Tags من القائمة، الطي على الاختيار الحالي، تمييز غير المسجّل بالبرتقالي، فتح لأعلى عند الحاجة، وإعادة استخدام أزرار الـ pills.

### 1.2.0

- الإصدار الأول.

## الترخيص

[MIT](LICENSE) © 2026 Muhammad Elanany
