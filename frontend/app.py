# app.py - Streamlit chat UI for the internal vLLM "qwen" service.
#
# Talks to the OpenAI-compatible /v1/chat/completions endpoint exposed by the
# in-cluster Service "vllm-service". Runs as a Deployment on a CPU node and is
# reached from outside via ingress-nginx.

import base64
import html
import json
import os

import requests
import streamlit as st
from PIL import Image

# ---------------------------------------------------------------------------
# Configuration (overridable via env vars so the image stays portable)
# ---------------------------------------------------------------------------
VLLM_URL = os.getenv(
    "VLLM_URL",
    "http://vllm-service.default.svc.cluster.local:8000/v1/chat/completions",
)
MODEL_NAME = os.getenv("MODEL_NAME", "qwen")
REQUEST_TIMEOUT = int(os.getenv("REQUEST_TIMEOUT", "120"))  # seconds

LOGO_PATH = os.path.join(os.path.dirname(__file__), "logo", "logo1_small.png")

# ---------------------------------------------------------------------------
# Monochrome icons (Lucide, MIT licensed, inlined so they work offline).
# Each value is the inner SVG markup; svg_icon() wraps it.
# ---------------------------------------------------------------------------
IC_CHAT = (
    '<path d="M2.992 16.342a2 2 0 0 1 .094 1.167l-1.065 3.29a1 1 0 0 0 1.236 '
    '1.168l3.413-.998a2 2 0 0 1 1.099.092 10 10 0 1 0-4.777-4.719" />'
)
IC_NEWCHAT = (
    '<path d="M12 3H5a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2v-7" />'
    '<path d="M18.375 2.625a1 1 0 0 1 3 3l-9.013 9.014a2 2 0 0 1-.853.505l-2.873'
    '.84a.5.5 0 0 1-.62-.62l.84-2.873a2 2 0 0 1 .506-.852z" />'
)
def svg_icon(inner, size=18, color="#1A1A2E", stroke=2):
    """Wrap Lucide inner markup into a sized, monochrome inline SVG."""
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{size}" height="{size}" '
        f'viewBox="0 0 24 24" fill="none" stroke="{color}" stroke-width="{stroke}" '
        f'stroke-linecap="round" stroke-linejoin="round" '
        f'style="vertical-align:middle;">{inner}</svg>'
    )


@st.cache_resource
def load_logo():
    """Load the logo once and reuse it across reruns (cheap on every rerun)."""
    return Image.open(LOGO_PATH)


@st.cache_resource
def logo_data_uri():
    """Base64 data-URI of the logo, so it can sit inline inside HTML text."""
    with open(LOGO_PATH, "rb") as fh:
        b64 = base64.b64encode(fh.read()).decode()
    return f"data:image/png;base64,{b64}"


# ---------------------------------------------------------------------------
# Page setup
# ---------------------------------------------------------------------------
logo = load_logo()

st.set_page_config(
    page_title="Qion",
    page_icon=logo,
    layout="centered",
    initial_sidebar_state="expanded",
)

# ---------------------------------------------------------------------------
# Global styling
# ---------------------------------------------------------------------------
st.markdown(
    """
    <style>
      /* --- font: Inter, close to Claude chat's UI sans --- */
      @import url('https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600;700&display=swap');
      html, body, [data-testid="stAppViewContainer"], [data-testid="stSidebar"],
      .stMarkdown, .stButton > button, input, textarea,
      h1, h2, h3, h4, .stChatInput textarea {
        font-family: 'Inter', -apple-system, BlinkMacSystemFont, 'Segoe UI',
                     Roboto, Helvetica, Arial, sans-serif !important;
      }

      /* --- hide only the deploy button / main menu / footer,
             but KEEP the sidebar collapse & expand controls working --- */
      #MainMenu {visibility: hidden;}
      [data-testid="stAppDeployButton"] {display: none;}
      footer {visibility: hidden;}
      [data-testid="stSidebarCollapsedControl"],
      [data-testid="stSidebarCollapseButton"] {
        display: flex !important;
        visibility: visible !important;
      }

      /* --- reading width --- */
      .block-container {max-width: 720px; padding-top: 2.5rem;}

      /* --- sidebar shell --- */
      section[data-testid="stSidebar"] {
        background: #FAFAFB;
        border-right: 1px solid rgba(0,0,0,0.07);
      }
      /* left-aligned, nav-style buttons everywhere */
      .stButton > button {
        width: 100%;
        justify-content: flex-start;
        text-align: left;
        background: transparent;
        border: 1px solid transparent;
        color: #1A1A2E;
        font-weight: 500;
        padding: 0.5rem 0.7rem;
        border-radius: 10px;
      }
      .stButton > button:hover {
        background: rgba(0,0,0,0.05);
        border-color: rgba(0,0,0,0.08);
        color: #1A1A2E;
      }
      .nav-active {
        display: flex; align-items: center; gap: 10px;
        background: rgba(0,0,0,0.06);
        color: #1A1A2E; font-weight: 600;
        padding: 0.55rem 0.7rem; border-radius: 10px;
        margin-bottom: 6px;
      }
      .sidebar-brand {
        font-size: 1.3rem; font-weight: 700; color: #1A1A2E; margin: 0;
      }
      .sidebar-label {
        font-size: 0.72rem; font-weight: 600; letter-spacing: 0.04em;
        text-transform: uppercase; color: #8A8A99; margin: 0.25rem 0 0.4rem 0.2rem;
      }
      .status-pill {
        display: inline-flex; align-items: center; gap: 7px;
        background: rgba(0,0,0,0.05); color: #1A1A2E;
        font-size: 0.8rem; font-weight: 600;
        padding: 0.35rem 0.75rem; border-radius: 999px;
      }
      .status-pill .dot {
        width: 8px; height: 8px; border-radius: 50%;
        background: #16A34A; display: inline-block;
      }

      /* --- assistant bubble as a soft neutral card --- */
      [data-testid="stChatMessage"] {
        background: #F6F6F7;
        border: 1px solid rgba(0,0,0,0.05);
        border-radius: 14px;
        padding: 0.5rem 0.8rem;
        box-shadow: 0 1px 2px rgba(0,0,0,0.04);
      }
    </style>
    """,
    unsafe_allow_html=True,
)

# Persist chat history across reruns.
if "messages" not in st.session_state:
    st.session_state.messages = []


# ---------------------------------------------------------------------------
# Sidebar: brand + monochrome icon navigation
# ---------------------------------------------------------------------------
with st.sidebar:
    st.markdown(
        "<div style='display:flex; align-items:center; gap:10px; margin:0.25rem 0;'>"
        f"<img src='{logo_data_uri()}' height='30' style='display:block;'/>"
        "<span class='sidebar-brand'>Qion</span>"
        "</div>",
        unsafe_allow_html=True,
    )

    st.divider()

    st.markdown(
        f'<div class="nav-active">{svg_icon(IC_CHAT)}<span>Trò chuyện</span></div>',
        unsafe_allow_html=True,
    )

    # "New chat" action: icon in a narrow column, button beside it.
    ic_col, btn_col = st.columns([1, 6], vertical_alignment="center")
    with ic_col:
        st.markdown(svg_icon(IC_NEWCHAT), unsafe_allow_html=True)
    if btn_col.button("Cuộc trò chuyện mới", key="new_chat"):
        st.session_state.messages = []
        st.rerun()

    st.markdown("<div style='height:42vh;'></div>", unsafe_allow_html=True)
    st.markdown(
        f'<div class="status-pill"><span class="dot"></span>vLLM • {MODEL_NAME}</div>',
        unsafe_allow_html=True,
    )

def render_user_message(content):
    """Render a user message as a right-aligned bubble with no avatar icon."""
    safe = html.escape(content).replace("\n", "<br>")
    st.markdown(
        '<div style="display:flex; justify-content:flex-end; margin:0.5rem 0;">'
        '<div style="background:rgba(0,0,0,0.05); padding:0.6rem 0.9rem;'
        ' border-radius:14px; max-width:75%; text-align:left;'
        ' box-shadow:0 1px 2px rgba(0,0,0,0.04); overflow-wrap:anywhere;">'
        f"{safe}</div></div>",
        unsafe_allow_html=True,
    )


def stream_vllm(chat_messages):
    """Yield reply tokens from vLLM as they arrive (OpenAI SSE streaming).

    Raises requests.RequestException on any network/HTTP failure so the caller
    can render a friendly error.
    """
    payload = {
        "model": MODEL_NAME,
        "messages": chat_messages,
        "temperature": 0.7,
        "stream": True,
    }
    with requests.post(
        VLLM_URL, json=payload, timeout=REQUEST_TIMEOUT, stream=True
    ) as response:
        response.raise_for_status()
        for line in response.iter_lines(decode_unicode=True):
            if not line or not line.startswith("data: "):
                continue
            data = line[len("data: ") :]
            if data.strip() == "[DONE]":
                break
            try:
                obj = json.loads(data)
            except json.JSONDecodeError:
                continue
            token = obj["choices"][0].get("delta", {}).get("content")
            if token:
                yield token


# ---------------------------------------------------------------------------
# Resolve the incoming prompt
# ---------------------------------------------------------------------------
prompt = st.chat_input("Nhập câu hỏi của bạn...")

show_welcome = not st.session_state.messages and prompt is None

# ---------------------------------------------------------------------------
# Welcome screen (empty state): greeting centered, chat input lifted to the
# middle (like Claude's home). Once a message exists, the input returns to
# the bottom automatically because this CSS is only injected while empty.
# ---------------------------------------------------------------------------
if show_welcome:
    st.markdown(
        """
        <style>
          [data-testid="stBottom"] {
            bottom: 34vh !important;
            background: transparent !important;
          }
          [data-testid="stBottom"] > div,
          [data-testid="stBottomBlockContainer"] {
            background: transparent !important;
          }
        </style>
        """,
        unsafe_allow_html=True,
    )
    st.markdown(
        "<div style='display:flex; align-items:center; justify-content:center;"
        " gap:16px; margin-top:20vh;'>"
        f"<img src='{logo_data_uri()}' height='52' style='display:block;'/>"
        "<h2 style='margin:0;'>Xin chào! Tôi có thể giúp gì cho bạn?</h2>"
        "</div>",
        unsafe_allow_html=True,
    )
else:
    for message in st.session_state.messages:
        if message["role"] == "user":
            render_user_message(message["content"])
        else:
            with st.chat_message("assistant", avatar=logo):
                st.markdown(message["content"])

# ---------------------------------------------------------------------------
# Handle a new prompt (streamed reply)
# ---------------------------------------------------------------------------
if prompt:
    st.session_state.messages.append({"role": "user", "content": prompt})
    render_user_message(prompt)

    with st.chat_message("assistant", avatar=logo):
        try:
            reply = st.write_stream(stream_vllm(st.session_state.messages))
            st.session_state.messages.append(
                {"role": "assistant", "content": reply}
            )
        except requests.exceptions.ConnectionError:
            st.error(
                "Không kết nối được tới vLLM. Kiểm tra `vllm-service` có đang "
                "chạy và truy cập được trong cluster không."
            )
        except requests.exceptions.Timeout:
            st.error("Model phản hồi quá lâu. Vui lòng thử lại.")
        except requests.exceptions.HTTPError as exc:
            st.error(f"vLLM trả về lỗi: {exc}")
        except (KeyError, ValueError):
            st.error("Nhận được phản hồi không hợp lệ từ vLLM.")
        except requests.exceptions.RequestException as exc:
            st.error(f"Request thất bại: {exc}")
