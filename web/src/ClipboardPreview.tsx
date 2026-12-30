import { useState } from "react"
import { History, Image, Link2, Sparkle, Star, Type } from "lucide-react"
import sunset from "./sunset.svg"

const clips = [
  { title: "周五 15:00 设计评审", icon: Type },
  { title: "copyup.beisi.tech", icon: Link2 },
  { title: "日落插画", icon: Image },
  { title: "#FF8070", icon: null },
]

export function ClipboardPreview() {
  const [savedOnly, setSavedOnly] = useState(false)
  const [saved, setSaved] = useState([clips[0], clips[2]])
  const visible = savedOnly ? saved : clips

  return (
    <section
      aria-label="CopyUp 菜单示意"
      className="preview relative mx-auto w-full max-w-[470px] rounded-xl border-3 bg-white shadow-[8px_8px_0] sm:text-lg"
    >
      <Sparkle
        aria-hidden
        className="absolute -top-8 -left-7 z-10 size-14 fill-accent stroke-[1.6] sm:-top-11 sm:-left-11 sm:size-19"
      />
      <div className="relative flex h-12 items-center justify-center rounded-t-[9px] border-b-3 bg-secondary text-xl font-black">
        <div aria-hidden className="absolute left-4 flex gap-1.5">
          <span className="size-3.5 rounded-full border-2 bg-primary" />
          <span className="size-3.5 rounded-full border-2 bg-accent" />
          <span className="size-3.5 rounded-full border-2 bg-white" />
        </div>
        CopyUp
      </div>
      <div className="preview-tabs grid grid-cols-2 border-b-2">
        <button
          type="button"
          aria-pressed={!savedOnly}
          onClick={() => setSavedOnly(false)}
          className="border-r-2"
        >
          <History />
          历史
        </button>
        <button
          type="button"
          aria-pressed={savedOnly}
          onClick={() => setSavedOnly(true)}
        >
          <Star />
          收藏
        </button>
      </div>
      <ul className="min-h-64 divide-y-2 px-3 sm:min-h-72 sm:px-5">
        {visible.map((clip) => {
          const isSaved = saved.includes(clip)
          return (
            <li
              key={clip.title}
              className="flex h-16 items-center gap-2 text-sm font-medium min-[375px]:gap-3 min-[375px]:text-base sm:h-18 sm:gap-4 sm:text-lg"
            >
              {clip.icon ? (
                <clip.icon className="size-5 shrink-0 sm:size-6" aria-hidden />
              ) : (
                <span
                  className="size-5 rounded-sm border-2 sm:size-6"
                  style={{ backgroundColor: clip.title }}
                />
              )}
              {clip.icon === Image ? (
                <img
                  src={sunset}
                  alt={clip.title}
                  className="h-12 max-w-48 min-w-0 rounded border-2 object-cover sm:h-14"
                />
              ) : (
                <span className="truncate">{clip.title}</span>
              )}
              <button
                type="button"
                aria-label={`收藏${clip.title}`}
                aria-pressed={isSaved}
                className="ml-auto grid size-10 shrink-0 place-items-center rounded hover:bg-amber-100"
                onClick={() =>
                  setSaved(
                    isSaved
                      ? saved.filter((item) => item !== clip)
                      : [...saved, clip]
                  )
                }
              >
                <Star className={isSaved ? "fill-accent" : ""} />
              </button>
            </li>
          )
        })}
        {!visible.length && (
          <li className="py-20 text-center text-base">
            点一下历史记录旁的星标，就能收藏。
          </li>
        )}
      </ul>
      <svg
        aria-hidden
        viewBox="0 0 88 96"
        className="pointer-events-none absolute -right-5 bottom-6 w-14 sm:-right-12 sm:bottom-6 sm:w-24"
      >
        <g
          stroke="currentColor"
          strokeWidth="4"
          strokeLinejoin="round"
          strokeLinecap="round"
        >
          <path
            d="M19 12 39 84 51 60 74 88 86 77 62 50 84 42Z"
            fill="currentColor"
          />
          <path
            d="M14 6 34 78 46 54 69 82 81 71 57 44 79 36Z"
            className="fill-primary"
          />
        </g>
      </svg>
    </section>
  )
}
