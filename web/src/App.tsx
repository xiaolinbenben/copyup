import {
  ArrowDown,
  ArrowUpRight,
  Copy,
  Download,
  Keyboard,
  MousePointerClick,
  ShieldCheck,
  Monitor,
} from "lucide-react"
import { ClipboardPreview } from "@/ClipboardPreview"
import { Button, buttonVariants } from "@/components/ui/button"
import {
  Accordion,
  AccordionContent,
  AccordionItem,
  AccordionTrigger,
} from "@/components/ui/accordion"
import {
  appStoreUrl,
  githubUrl,
  downloadPath,
  privacyPolicyUrl,
  sourceLicenseUrl,
  supportUrl,
} from "@/site"

const downloadUrl = `${import.meta.env.BASE_URL}${downloadPath}`

const steps = [
  {
    icon: Copy,
    color: "bg-accent",
    title: "照常复制",
    body: "用 ⌘\u00a0+\u00a0C 复制文字、链接或图片，CopyUp 会自动记下。",
  },
  {
    icon: Keyboard,
    color: "bg-secondary",
    title: "调出剪贴板",
    body: "按 Ctrl\u00a0+\u00a0V 查看历史，按 Ctrl\u00a0+\u00a0B 打开收藏。面板就在鼠标旁。",
  },
  {
    icon: MousePointerClick,
    color: "bg-primary",
    title: "点一下粘贴",
    body: "点选需要的那一条，内容就会贴到你正在输入的位置。",
  },
]

const questions = [
  {
    id: "windows",
    question: "Mac 上怎么用 Windows 的 Win + V？",
    answer:
      "安装 CopyUp 后，按 Control + V 就能翻看剪贴板历史。点一下星标，还可以把常用内容收进收藏。",
  },
  {
    id: "mac",
    question: "哪些 Mac 能用？",
    answer:
      "需要搭载 Apple Silicon 芯片的 Mac，系统为 macOS 13 Ventura 或更高版本。暂不支持 Intel 机型。",
  },
  {
    id: "shortcut",
    question: "能修改快捷键吗？",
    answer:
      "可以。在 CopyUp 设置里，你可以分别修改打开历史、打开收藏和清空历史的快捷键。",
  },
  {
    id: "price",
    question: "两个版本的数据互通吗？",
    answer:
      "不互通。官网版和 Mac App Store 版各自保存历史和收藏，切换版本时不会迁移数据。",
  },
  {
    id: "privacy",
    question: "复制的密码也会保存吗？",
    answer:
      "CopyUp 默认忽略应用标记为机密的内容。未标记的敏感信息仍可能保存在本机，CopyUp 不会单独加密这些记录。",
  },
]

function DownloadLink({ size }: { size: "sm" | "xl" }) {
  return (
    <Button
      asChild
      size={size}
      className="rounded-[5px] border-2 bg-blueprint text-black max-sm:px-3 sm:[&_svg]:size-5"
    >
      <a href={downloadUrl}>
        <Download strokeWidth={2.5} />
        免费下载
      </a>
    </Button>
  )
}

function App() {
  return (
    <>
      <a
        href="#content"
        className={buttonVariants({
          className:
            "sr-only focus:not-sr-only focus:fixed focus:top-3 focus:left-3 focus:z-50",
        })}
      >
        跳到内容
      </a>

      <header className="sticky top-0 z-20 border-b-3 bg-white">
        <div className="wrap flex h-16 items-center justify-between sm:h-19">
          <a
            href="#top"
            className="flex items-center gap-1.5 text-2xl font-black tracking-tight sm:text-3xl"
          >
            <img
              src={`${import.meta.env.BASE_URL}apple-touch-icon.png`}
              alt=""
              width={48}
              height={48}
              className="size-11 sm:size-12"
            />
            CopyUp
          </a>
          <nav
            aria-label="页面"
            className="hidden items-center gap-9 font-bold md:flex"
          >
            <a href="#use">怎么用</a>
            <a href="#editions">版本对比</a>
            <a href="#privacy">隐私</a>
            <a href="#faq">常见问题</a>
          </nav>
          <DownloadLink size="sm" />
        </div>
      </header>

      <main id="content">
        <section id="top" className="grid-paper border-b-3">
          <div className="wrap grid grid-cols-1 items-center gap-12 py-11 sm:gap-15 sm:py-14 lg:grid-cols-[1fr_0.96fr] lg:gap-12 lg:py-24">
            <div className="max-lg:text-center">
              <p className="inline-flex -rotate-2 items-center gap-2 rounded border-2 bg-white px-3 py-1.5 text-sm font-bold shadow-[3px_3px_0]">
                <Monitor size={17} strokeWidth={2.5} aria-hidden />
                Mac 菜单栏剪贴板
              </p>
              <h1 className="mt-6 text-[clamp(2.5rem,13vw,5rem)] leading-[1.18] font-black tracking-tight lg:text-[clamp(4rem,6.3vw,5rem)]">
                复制过的，
                <br />
                随时<span className="highlight">贴回来</span>。
              </h1>
              <p className="mt-6 max-w-[24em] leading-relaxed font-medium text-balance max-lg:mx-auto sm:text-xl">
                按下 <strong>Ctrl + V</strong>
                ，找回复制过的文字、链接和图片。点亮星标，收藏常用内容。
              </p>
              <div className="mt-8 flex flex-col gap-4 max-lg:justify-center max-sm:mx-auto max-sm:max-w-xs sm:flex-row sm:*:px-6">
                <DownloadLink size="xl" />
                <Button
                  asChild
                  size="xl"
                  variant="outline"
                  className="rounded-[5px] border-2 bg-white px-4 normal-case"
                >
                  <a href={appStoreUrl}>
                    Mac App Store <ArrowUpRight />
                  </a>
                </Button>
              </div>
              <p className="mt-5 flex flex-wrap items-center gap-x-5 gap-y-3 text-sm font-medium text-neutral-700 max-lg:justify-center">
                适用于 Apple Silicon · macOS 13 及以上
                <a
                  className="inline-flex items-center gap-1.5 font-bold text-black underline decoration-2 underline-offset-5"
                  href="#use"
                >
                  看看怎么用 <ArrowDown size={18} strokeWidth={2.5} />
                </a>
              </p>
            </div>
            <div className="px-3 sm:px-6">
              <ClipboardPreview />
            </div>
          </div>
        </section>

        <section id="use" className="wrap py-14 lg:py-18">
          <h2 className="sr-only">怎么用</h2>
          <ol className="grid gap-9 md:grid-cols-3 md:gap-0 md:divide-x-2">
            {steps.map(({ title, body, icon: Icon, color }, index) => (
              <li
                key={title}
                className="flex gap-5 md:flex-col md:px-8 md:first:pl-0 md:last:pr-0 lg:px-12"
              >
                <span
                  className={`grid size-13 shrink-0 -rotate-4 place-items-center rounded-[7px] border-2 shadow-[3px_3px_0] ${color}`}
                >
                  <Icon size={28} strokeWidth={2.3} aria-hidden />
                </span>
                <div>
                  <h3 className="flex items-baseline gap-3 text-2xl font-black">
                    <span className="font-mono text-lg">0{index + 1}</span>
                    {title}
                  </h3>
                  <p className="mt-2 leading-relaxed font-medium text-balance">
                    {body}
                  </p>
                </div>
              </li>
            ))}
          </ol>
        </section>

        <section id="editions" className="border-y-3 bg-accent">
          <div className="split wrap">
            <div>
              <h2>选择版本</h2>
              <p className="mt-4 text-sm leading-relaxed font-medium sm:text-base">
                官网版免费，保存 10 条历史和 5 条收藏。
                <br />
                App Store 版付费，历史和收藏均不限量。
              </p>
            </div>
            <div className="overflow-hidden rounded-[7px] border-2 bg-white shadow-[6px_6px_0]">
              <table className="w-full text-center text-sm font-medium sm:text-base">
                <thead>
                  <tr>
                    <td />
                    <th scope="col" className="bg-blueprint">
                      官网版
                    </th>
                    <th scope="col">App Store 版</th>
                  </tr>
                </thead>
                <tbody>
                  <tr>
                    <th scope="row">历史</th>
                    <td>最近 10 条</td>
                    <td>不限数量</td>
                  </tr>
                  <tr>
                    <th scope="row">收藏</th>
                    <td>5 条</td>
                    <td>不限数量</td>
                  </tr>
                  <tr>
                    <th scope="row">获取</th>
                    <td>
                      <DownloadLink size="sm" />
                    </td>
                    <td>
                      <Button
                        asChild
                        size="sm"
                        variant="outline"
                        className="rounded-[5px] border-2 normal-case max-sm:px-3"
                      >
                        <a href={appStoreUrl}>
                          App Store <ArrowUpRight />
                        </a>
                      </Button>
                    </td>
                  </tr>
                </tbody>
              </table>
            </div>
          </div>
        </section>

        <section id="privacy" className="border-b-3 bg-secondary">
          <div className="wrap flex flex-wrap items-center gap-5 py-9">
            <ShieldCheck size={42} strokeWidth={2.3} aria-hidden />
            <div>
              <h2 className="text-xl font-black text-balance sm:text-2xl">
                剪切板内容均本地处理，不上传云端。
              </h2>
              <p className="mt-1 font-medium">
                两个版本都不收集使用统计，也不接入第三方崩溃上报服务。
              </p>
            </div>
            <a
              href={privacyPolicyUrl}
              className="inline-flex items-center gap-1 font-bold underline underline-offset-4 md:ml-auto"
            >
              查看隐私政策 <ArrowUpRight size={18} />
            </a>
          </div>
        </section>

        <section id="faq" className="split wrap">
          <h2>常见问题</h2>
          <Accordion
            type="single"
            collapsible
            className="overflow-hidden rounded-[7px] border-2 shadow-[5px_5px_0]"
          >
            {questions.map((item) => (
              <AccordionItem
                key={item.id}
                value={item.id}
                className="border-0 border-b-2 shadow-none last:border-b-0"
              >
                <AccordionTrigger className="cursor-pointer gap-3 bg-white p-5 text-left tracking-normal normal-case hover:bg-blue-50">
                  {item.question}
                </AccordionTrigger>
                <AccordionContent className="bg-white p-5 text-base leading-relaxed font-medium">
                  {item.answer}
                </AccordionContent>
              </AccordionItem>
            ))}
          </Accordion>
        </section>
      </main>

      <footer className="border-t-3 bg-blueprint">
        <div className="wrap flex flex-wrap items-center justify-between gap-5 py-8 text-sm font-medium">
          <p>CopyUp 基于开源项目 Clipy 开发，遵循 MIT 许可证。</p>
          <div className="flex flex-wrap gap-5 font-bold">
            <a href={githubUrl}>GitHub</a>
            <a href={privacyPolicyUrl}>隐私政策</a>
            <a href={supportUrl}>技术支持</a>
            <a href={sourceLicenseUrl}>许可证</a>
          </div>
        </div>
      </footer>
    </>
  )
}

export default App
