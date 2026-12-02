import enUsRaw from '../../i18n/en-us.lang?raw'
import zhCnRaw from '../../i18n/zh-cn.lang?raw'

export type Language = 'zh-cn' | 'en-us'

export const languages: readonly Language[] = ['zh-cn', 'en-us']

export const defaultLanguage: Language = 'zh-cn'

// 文案的唯一事实来源是 frontend/i18n/*.lang；JSON 给不出键的字面量类型，所以键按字符串处理，
// 漏配由下面的一致性检查与「未知键原样返回」来暴露。
export type MessageKey = string

function parseTable(raw: string, name: string): Record<string, string> {
  const parsed: unknown = JSON.parse(raw)
  if (typeof parsed !== 'object' || parsed === null || Array.isArray(parsed)) {
    throw new Error(`${name} is not a json object`)
  }

  return parsed as Record<string, string>
}

const tables: Record<Language, Record<string, string>> = {
  'zh-cn': parseTable(zhCnRaw, 'zh-cn.lang'),
  'en-us': parseTable(enUsRaw, 'en-us.lang'),
}

const baseKeys = Object.keys(tables['zh-cn'])
const missing = [
  ...baseKeys.filter((key) => !(key in tables['en-us'])),
  ...Object.keys(tables['en-us']).filter((key) => !(key in tables['zh-cn'])),
]
if (missing.length > 0) {
  throw new Error(`language files disagree on keys: ${missing.join(', ')}`)
}

export type TextArgs = readonly (string | number)[]

export function isLanguage(value: unknown): value is Language {
  return value === 'zh-cn' || value === 'en-us'
}

export function otherLanguage(lang: Language): Language {
  return lang === 'zh-cn' ? 'en-us' : 'zh-cn'
}

/** 未配置的键原样返回键名：漏配要能在界面上一眼看见，不做回退。 */
export function t(lang: Language, key: MessageKey, args: TextArgs = []): string {
  const template = tables[lang][key] ?? key
  return template.replace(/\{(\d+)\}/g, (placeholder, index: string) => {
    const value = args[Number(index)]
    return value === undefined ? placeholder : String(value)
  })
}
