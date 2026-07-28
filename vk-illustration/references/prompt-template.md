# 单张生图与改图模板

## 使用顺序

1. 把 `../assets/ghost-character-reference.png` 作为角色身份与表情范围参考。
2. 用文字明确当前情绪，不复制参考图的贴纸网格、表情数量或构图。
3. 选择“简洁正文图”或“多彩知识首图”，再填写主题、动作、物件、颜色和标注。
4. 多彩首图需要校准时，先查看 `../assets/colorful-knowledge-map-reference.png`，把色彩关系转写到提示词；不要默认把带播放器界面的截图直接传给生图模型。
5. 每次生成一张独立图片。

## 单张生图模板

    Generate one standalone horizontal hand-drawn illustration for Chinese content.

    Use the attached ghost image only as identity and expression-range reference. Do not reproduce its 3-by-6 sticker grid, accessories, multiple poses, or original layout.

    Character lock:
    One small opaque white marshmallow-like ghost with a rounded dome fused into a squat pear-shaped body, a scalloped lower hem with three or four soft rounded lobes, a clear slightly uneven hand-drawn outline in black, deep navy, or warm charcoal, two small expressive eyes, a tiny expressive mouth, two short flexible nub arms, and no visible legs. Keep the silhouette consistent while changing eyes, brows, mouth, blush, tears, action marks, pose, and accessories to match the emotion.

    Visual mode:
    {简洁正文图 / 多彩知识首图}

    Core idea:
    {这张图要表达的一句话}

    Scene and action:
    {小幽灵在哪里、用什么动作推动因果、主要物件是什么}

    Emotion and performance:
    {主情绪 + 具体眼睛、眉毛、嘴型、姿态、泪线或动作符号；不要只写“可爱”}

    Composition:
    {比例、标题位置、中心物件、信息流向和留白}

    Chinese text:
    {必须逐字准确的标题与短标注；不需要时写 none}

    Color system:
    Use white as the base and dark navy or charcoal for hierarchy. For a simple article illustration, choose 1-3 accents. For a colorful knowledge cover, choose 3-6 coordinated accents from vivid orange, misty blue, fresh green, butter yellow, soft pink, and light beige. Repeat colors by information group; do not color every surface.

    Constraints:
    Preserve one core story and clear hierarchy. No sticker sheet, commercial vector mascot, 3D render, horror ghost, pointed sheet tail, transparency, random rainbow colors, gradients, heavy shadows, paper texture, complex realistic UI, logos, or watermarks. Use multiple ghosts only when comparison, collaboration, or emotional progression requires them.

## 无字底图

逐字准确比手写感更重要时，把文字要求改成：

    No text, letters, numbers, logos, or watermarks. Reserve clean blank areas near the relevant objects for later typesetting.

## 角色身份修复

    Edit the provided illustration while preserving its meaning, colors, and layout. Redraw the recurring character to match the attached white-ghost identity: squat opaque white body, rounded dome, three or four soft scallops at the bottom, clear hand-drawn dark outline, minimal expressive eyes and mouth, short nub arms, no legs, and no pointed tail. Preserve the existing emotion unless the user asks to change it.

## 表情增强

    Keep the same ghost identity, scene, text, color palette, and composition. Change only the character performance so the emotion clearly reads as {情绪}: {眼睛}, {眉毛}, {嘴型}, {姿态}, {眼泪/汗滴/怒气/问号/星光}. Blush is optional and must follow the emotion rather than appear automatically.

## 多彩化改图

    Keep the composition, text, character identity, and information hierarchy unchanged. Expand the palette using deep navy for primary text and outlines, vivid orange for the main concept or path, and 2-4 supporting colors chosen from misty blue, fresh green, butter yellow, soft pink, and light beige. Repeat colors by semantic group. Do not recolor every surface, add gradients, or reduce white space.

## 去字

    Edit the provided image. Remove only the text "{要删除的文字}" and any underline or arrow that belongs only to that text. Fill the area with the same clean background. Preserve the character, objects, colors, composition, aspect ratio, and line style. Add no new text or objects.

## 加强参与感

    Regenerate the same core idea with the same white-ghost identity, but make the ghost physically necessary to the causal action. Let it push, pull, repair, carry, connect, catch, sort, or hold the main object. Match its facial expression and body pose to the difficulty and outcome of that action.
