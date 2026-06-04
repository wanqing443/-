-- ============================================================
-- 慢信Lite — Supabase 数据库表结构
-- ============================================================
-- 使用说明：
--   1. 在 Supabase Dashboard → SQL Editor 中执行本文件
--   2. 表会自动开启 RLS（行级安全），用户只能操作自己的信件
--   3. 依赖 Supabase Auth（auth.users 表），user_id 外键关联
-- ============================================================

-- 1. 创建信件表
CREATE TABLE IF NOT EXISTS public.letters (
  -- 信件唯一ID：使用 UUID 保证全局唯一，避免自增 ID 被猜测
  id            UUID        PRIMARY KEY DEFAULT gen_random_uuid(),

  -- 关联 Supabase Auth 用户：谁投递了这封信
  user_id       UUID        NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,

  -- 信件正文内容：使用 TEXT 而非 VARCHAR，不限制长度
  content       TEXT        NOT NULL,

  -- 用户选择的投递延迟天数（1 / 7 / 30），用于展示和计算
  delivery_days SMALLINT    NOT NULL CHECK (delivery_days IN (1, 7, 30)),

  -- 信件创建时间（用户点击"投递信件"的时刻）
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),

  -- 预计投递时间 = created_at + delivery_days 天
  -- 到了这个时间之后，信件才会出现在收信箱
  deliver_at    TIMESTAMPTZ NOT NULL,

  -- 是否已被用户查看/接收（替代"已读"概念）
  -- 默认 false：信件投递后未被打开过
  is_received   BOOLEAN     NOT NULL DEFAULT false,

  -- 接收时间：用户第一次在收信箱打开这封信的时间
  received_at   TIMESTAMPTZ DEFAULT NULL,

  -- 回复内容：用户点击"回复"后填写的内容（最多 100 字由前端限制）
  reply_content TEXT        DEFAULT NULL,

  -- 回复时间：用户点击"发送回复"的时刻
  replied_at    TIMESTAMPTZ DEFAULT NULL,

  -- 漂流标记：用户点击"漂流"后标记为 true
  is_drifted    BOOLEAN     NOT NULL DEFAULT false,

  -- 漂流时间
  drifted_at    TIMESTAMPTZ DEFAULT NULL
);

-- 2. 字段用途速查表
-- ┌──────────────┬──────────┬──────────────────────────────────────┐
-- │ 字段          │ 类型      │ 用途                                  │
-- ├──────────────┼──────────┼──────────────────────────────────────┤
-- │ id           │ UUID     │ 信件全局唯一标识，作为主键               │
-- │ user_id      │ UUID     │ 关联 auth.users，标识信件所属用户        │
-- │ content      │ TEXT     │ 信件正文，不限长度                       │
-- │ delivery_days│ SMALLINT │ 投递延迟：1/7/30 天，CHECK 约束保证合法  │
-- │ created_at   │ TIMESTAMPTZ│ 投递时间（用户点击按钮的时刻）         │
-- │ deliver_at   │ TIMESTAMPTZ│ 计划投递时间（= created_at + N 天）   │
-- │ is_received  │ BOOLEAN  │ 信件是否已被接收/打开，默认 false         │
-- │ received_at  │ TIMESTAMPTZ│ 信件被首次打开的时间，NULL 表示未打开  │
-- │ reply_content│ TEXT     │ 用户回复内容，NULL 表示未回复            │
-- │ replied_at   │ TIMESTAMPTZ│ 回复时间，NULL 表示未回复              │
-- │ is_drifted   │ BOOLEAN  │ 是否已漂流，默认 false                   │
-- │ drifted_at   │ TIMESTAMPTZ│ 漂流时间，NULL 表示未漂流              │
-- └──────────────┴──────────┴──────────────────────────────────────┘

-- 3. 创建索引（提升查询性能）
-- 按用户查询信件列表（"我的"页面）
CREATE INDEX IF NOT EXISTS idx_letters_user_id
  ON public.letters (user_id);

-- 按投递时间查询已到期的信件（收信箱：deliver_at <= now()）
CREATE INDEX IF NOT EXISTS idx_letters_deliver_at
  ON public.letters (deliver_at);

-- 组合索引：按用户 + 投递时间查询未处理的信件
CREATE INDEX IF NOT EXISTS idx_letters_user_deliver
  ON public.letters (user_id, deliver_at);

-- 按创建时间倒序查询（"我的"页面排序）
CREATE INDEX IF NOT EXISTS idx_letters_created_at
  ON public.letters (created_at DESC);

-- 4. 启用行级安全（Row Level Security）
-- 这是最关键的安全配置：防止用户查看/修改别人的信件
ALTER TABLE public.letters ENABLE ROW LEVEL SECURITY;

-- 5. RLS 策略定义

-- 5.1 查询策略：用户只能查看自己的信件
CREATE POLICY "用户只能查看自己的信件"
  ON public.letters
  FOR SELECT
  TO authenticated
  USING (auth.uid() = user_id);

-- 5.2 插入策略：用户只能创建属于自己的信件
CREATE POLICY "用户只能创建自己的信件"
  ON public.letters
  FOR INSERT
  TO authenticated
  WITH CHECK (auth.uid() = user_id);

-- 5.3 更新策略：用户只能更新自己的信件
--     （用于标记已接收、添加回复、标记漂流）
CREATE POLICY "用户只能更新自己的信件"
  ON public.letters
  FOR UPDATE
  TO authenticated
  USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);

-- 5.3b 收信策略：任何人都可以查看已到投递时间的信件（慢信核心机制）
--     这条策略与 5.1「只能查看自己的信件」取并集
--     效果：用户能看到自己所有信件 + 任意用户已到投递时间的信件
CREATE POLICY "任何人都可以查看已到投递时间的信件"
  ON public.letters
  FOR SELECT
  TO authenticated
  USING (deliver_at <= now());

-- 5.3c 收信更新策略：任何人都可以更新已到投递时间的信件
--     （用于标记已接收、添加回复、标记漂流）
--     这条策略与 5.3「只能更新自己的信件」取并集
--     效果：用户能更新自己所有信件 + 任意用户已到投递时间的信件
CREATE POLICY "任何人都可以更新已到投递时间的信件"
  ON public.letters
  FOR UPDATE
  TO authenticated
  USING (deliver_at <= now())
  WITH CHECK (deliver_at <= now());

-- 5.4 删除策略（可选）：禁止删除，保留历史记录
--     如需允许用户删除自己的信件，取消下面的注释：
-- CREATE POLICY "用户只能删除自己的信件"
--   ON public.letters
--   FOR DELETE
--   TO authenticated
--   USING (auth.uid() = user_id);

-- 6. 常用查询示例（参考用，不需要执行）
-- 6.1 获取收信箱中待处理的信件（已到投递时间、未接收、未回复、未漂流）
-- SELECT * FROM public.letters
-- WHERE user_id = auth.uid()
--   AND deliver_at <= now()
--   AND is_received = false
--   AND reply_content IS NULL
--   AND is_drifted = false
-- ORDER BY deliver_at DESC
-- LIMIT 1;

-- 6.2 获取"我的"页面信件历史
-- SELECT * FROM public.letters
-- WHERE user_id = auth.uid()
-- ORDER BY created_at DESC;

-- 6.3 标记信件为已接收
-- UPDATE public.letters
-- SET is_received = true, received_at = now()
-- WHERE id = '<letter_id>' AND user_id = auth.uid();

-- 6.4 添加回复
-- UPDATE public.letters
-- SET reply_content = '<回复内容>', replied_at = now()
-- WHERE id = '<letter_id>' AND user_id = auth.uid();

-- 6.5 标记漂流
-- UPDATE public.letters
-- SET is_drifted = true, drifted_at = now()
-- WHERE id = '<letter_id>' AND user_id = auth.uid();
