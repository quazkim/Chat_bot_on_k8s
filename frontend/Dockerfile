# Frontend chatbot image: Streamlit UI for the vLLM "qwen" service.
FROM python:3.10-slim

WORKDIR /app

# Install only what the UI needs (pillow for the logo image).
RUN pip install --no-cache-dir streamlit requests pillow

# Copy the app, the logo, and the Streamlit theme config.
COPY app.py .
COPY logo/ ./logo/
COPY .streamlit/ ./.streamlit/

# Streamlit serves on 8501.
EXPOSE 8501

CMD ["streamlit", "run", "app.py", "--server.port=8501", "--server.address=0.0.0.0"]
