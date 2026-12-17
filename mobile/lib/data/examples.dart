import '../domain/recipe.dart';

const samples = [
  Recipe(
    'rice',
    'rice1',
    '白米饭',
    '主食',
    [Part('大米', 75000), Part('盐', null, seasoning: true)],
    individual: true,
    instructions: '大米淘洗干净，加水焖熟，静置五分钟后翻松。',
  ),
  Recipe(
    'tomato',
    'tomato1',
    '番茄炒蛋',
    '家常菜',
    [Part('番茄', 120000), Part('鸡蛋', 50000), Part('盐', 1000, seasoning: true)],
    instructions: '鸡蛋炒至凝固后盛出。番茄炒出汁，倒回鸡蛋拌匀。',
    notes: '喜欢汤汁多的可以加少量水。',
  ),
  Recipe(
    'porridge',
    'porridge1',
    '南瓜小米粥',
    '主食',
    [Part('南瓜', 80000), Part('小米', 35000)],
    individual: true,
    instructions: '南瓜切丁，与洗净的小米一起煮软。',
  ),
  Recipe('greens', 'greens1', '香菇青菜', '家常菜', [
    Part('青菜', 100000),
    Part('香菇', 40000),
    Part('生抽', 5000, unit: 'ml', seasoning: true),
  ], instructions: '香菇切片，先炒香菇再下青菜。'),
  Recipe('soup', 'soup1', '番茄蛋花汤', '汤羹', [
    Part('番茄', 70000),
    Part('鸡蛋', 25000),
    Part('葱花', null, seasoning: true),
  ], instructions: '番茄煮软，转小火淋入蛋液。'),
  Recipe(
    'milk',
    'milk1',
    '热牛奶',
    '饮品',
    [Part('牛奶', 200000, unit: 'ml')],
    individual: true,
    instructions: '小火加热，温热即可。',
  ),
  Recipe(
    'noodle',
    'noodle1',
    '青菜面',
    '主食',
    [Part('面条', 90000), Part('青菜', 50000)],
    individual: true,
    instructions: '面条煮熟前加入青菜。',
  ),
  Recipe('chicken', 'chicken1', '土豆炖鸡', '家常菜', [
    Part('鸡腿肉', 150000),
    Part('土豆', 100000),
    Part('姜', null, seasoning: true),
  ], instructions: '鸡肉煎香，加水炖煮，放入土豆炖至鸡肉熟透。'),
];
