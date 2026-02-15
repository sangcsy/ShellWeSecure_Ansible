import { useState, useRef, useEffect } from "react";
import { GoogleGenerativeAI } from "@google/generative-ai";
import { Bot, Send, Loader2, User } from "lucide-react";
import { Input } from "./ui/input";
import { getDashboardTheme } from "./ui/dashboard-theme";

interface Message {
  role: "user" | "assistant";
  content: string;
  timestamp: Date;
}

interface SecurityChatbotProps {
  isDarkMode: boolean;
  vulnerabilities: any[];
}

const CHATBOT_STORAGE_KEY = "security_chatbot_messages_v1";
const CHATBOT_APIKEY_STORAGE_KEY = "security_chatbot_apikey_v1";

const DEFAULT_ASSISTANT_MESSAGE: Message = {
  role: "assistant",
  content: "안녕하세요! 보안 취약점에 대해 궁금한 점이 있으신가요? 취약점 분석, 해결 방법, 보안 권장사항 등에 대해 질문해주세요.",
  timestamp: new Date(),
};

const prettifyAssistantResponse = (raw: string) => {
  let text = raw.replace(/\r\n/g, "\n");
  text = text.replace(/^#{1,6}\s*/gm, "");
  text = text.replace(/\*\*(.*?)\*\*/g, "$1");
  text = text.replace(/`([^`]+)`/g, "$1");
  text = text.replace(/^\s*[-*]\s+/gm, "• ");
  text = text.replace(/^\s*```[a-zA-Z]*\s*$/gm, "");
  text = text.replace(/\n{3,}/g, "\n\n");
  return text.trim();
};

export function SecurityChatbot({ isDarkMode, vulnerabilities }: SecurityChatbotProps) {
  const [messages, setMessages] = useState<Message[]>([DEFAULT_ASSISTANT_MESSAGE]);
  const [input, setInput] = useState("");
  const [isLoading, setIsLoading] = useState(false);
  const [apiKey, setApiKey] = useState("");
  const [showApiKeyInput, setShowApiKeyInput] = useState(true);
  const messagesEndRef = useRef<HTMLDivElement>(null);

  const scrollToBottom = () => {
    messagesEndRef.current?.scrollIntoView({ behavior: "smooth" });
  };

  useEffect(() => {
    scrollToBottom();
  }, [messages]);

  useEffect(() => {
    try {
      const savedApiKey = localStorage.getItem(CHATBOT_APIKEY_STORAGE_KEY) ?? "";
      const savedMessagesRaw = localStorage.getItem(CHATBOT_STORAGE_KEY);
      if (savedApiKey.trim()) {
        setApiKey(savedApiKey);
        setShowApiKeyInput(false);
      }
      if (savedMessagesRaw) {
        const parsed = JSON.parse(savedMessagesRaw) as Array<{ role: "user" | "assistant"; content: string; timestamp: string }>;
        if (Array.isArray(parsed) && parsed.length > 0) {
          setMessages(
            parsed.map((m) => ({
              role: m.role,
              content: m.content,
              timestamp: new Date(m.timestamp),
            }))
          );
        }
      }
    } catch {
      setMessages([DEFAULT_ASSISTANT_MESSAGE]);
    }
  }, []);

  useEffect(() => {
    try {
      localStorage.setItem(CHATBOT_STORAGE_KEY, JSON.stringify(messages));
    } catch {
      // ignore storage write failures
    }
  }, [messages]);

  useEffect(() => {
    try {
      if (apiKey.trim()) {
        localStorage.setItem(CHATBOT_APIKEY_STORAGE_KEY, apiKey);
      } else {
        localStorage.removeItem(CHATBOT_APIKEY_STORAGE_KEY);
      }
    } catch {
      // ignore storage write failures
    }
  }, [apiKey]);

  const theme = getDashboardTheme(isDarkMode);
  const { cardBg, borderColor, textPrimary, textSecondary, hoverBg } = theme;
  const userMsgBg = isDarkMode ? "bg-orange-900/30" : "bg-orange-100";
  const assistantMsgBg = isDarkMode ? "bg-[#161d22]" : "bg-[#edf2f5]";

  const sendMessage = async () => {
    if (!input.trim() || isLoading) return;

    if (!apiKey) {
      alert("Gemini API 키를 먼저 입력해주세요.");
      return;
    }

    const userMessage: Message = {
      role: "user",
      content: input,
      timestamp: new Date()
    };

    setMessages(prev => [...prev, userMessage]);
    setInput("");
    setIsLoading(true);

    try {
      const genAI = new GoogleGenerativeAI(apiKey);
      const model = genAI.getGenerativeModel({ model: "gemini-2.5-flash" });

      // 취약점 데이터를 컨텍스트로 제공
      const context = `
당신은 보안 전문가입니다. 다음은 현재 시스템의 보안 취약점 데이터입니다:

${vulnerabilities.map(v => `
- 코드: ${v.code}
- 항목: ${v.title}
- 상태: ${v.status}
- 심각도: ${v.severity}
- 설명: ${v.description}
- 현재 상태: ${v.currentState}
- 권장 상태: ${v.recommendedState}
- 카테고리: ${v.category}
`).join('\n')}

이 데이터를 참고하여 사용자의 질문에 답변해주세요. 답변은 한국어로 작성하고, 구체적이고 실용적인 조언을 제공해주세요.
응답 형식은 읽기 쉬운 일반 텍스트로 작성하고, 과도한 마크다운 기호(#, **, \`\`\` 등)는 사용하지 마세요.
`;

      const prompt = context + "\n\n사용자 질문: " + input;
      const result = await model.generateContent(prompt);
      const response = await result.response;
      const text = response.text();

      const assistantMessage: Message = {
        role: "assistant",
        content: prettifyAssistantResponse(text),
        timestamp: new Date()
      };

      setMessages(prev => [...prev, assistantMessage]);
    } catch (error) {
      console.error("Error calling Gemini API:", error);
      const errorMessage: Message = {
        role: "assistant",
        content: "죄송합니다. 오류가 발생했습니다. API 키가 올바른지 확인해주세요.",
        timestamp: new Date()
      };
      setMessages(prev => [...prev, errorMessage]);
    } finally {
      setIsLoading(false);
    }
  };

  const handleKeyPress = (e: React.KeyboardEvent) => {
    if (e.key === "Enter" && !e.shiftKey) {
      e.preventDefault();
      sendMessage();
    }
  };

  if (showApiKeyInput) {
    return (
      <div className={`border ${borderColor} ${cardBg} p-4 flex flex-col h-full`}>
        <div className={`text-xs ${textSecondary} mb-4 flex items-center gap-2`}>
          <Bot className="size-4 text-orange-500" />
          <span>보안 AI 어시스턴트</span>
        </div>
        
        <div className="flex-1 flex items-center justify-center">
          <div className="max-w-md w-full space-y-4">
            <div className={`text-sm ${textPrimary} text-center`}>
              Gemini API를 사용하려면 API 키가 필요합니다.
            </div>
            <div className={`text-xs ${textSecondary} text-center`}>
              <a 
                href="https://aistudio.google.com/app/apikey" 
                target="_blank" 
                rel="noopener noreferrer"
                className="text-orange-500 hover:underline"
              >
                Google AI Studio
              </a>
              에서 무료 API 키를 발급받을 수 있습니다.
            </div>
            <Input
              type="password"
              placeholder="Gemini API 키 입력..."
              value={apiKey}
              onChange={(e) => setApiKey(e.target.value)}
              className={`font-mono text-xs ${cardBg} ${textPrimary} border ${borderColor}`}
              onKeyPress={(e) => {
                if (e.key === "Enter" && apiKey.trim()) {
                  setShowApiKeyInput(false);
                }
              }}
            />
            <button
              onClick={() => {
                if (apiKey.trim()) {
                  setShowApiKeyInput(false);
                }
              }}
              disabled={!apiKey.trim()}
              className={`w-full px-4 py-2 rounded border ${borderColor} ${cardBg} ${textPrimary} text-xs transition-colors hover:bg-orange-500/10 disabled:opacity-50 disabled:cursor-not-allowed`}
            >
              시작하기
            </button>
          </div>
        </div>
      </div>
    );
  }

  return (
    <div className={`border ${borderColor} ${cardBg} flex flex-col h-full`}>
      <div className={`p-3 border-b ${borderColor} flex items-center justify-between shrink-0`}>
        <div className={`text-xs ${textSecondary} flex items-center gap-2`}>
          <Bot className="size-4 text-orange-500" />
          <span>보안 AI 어시스턴트</span>
        </div>
        <button
          onClick={() => {
            setApiKey("");
            setShowApiKeyInput(true);
            setMessages([DEFAULT_ASSISTANT_MESSAGE]);
            try {
              localStorage.removeItem(CHATBOT_APIKEY_STORAGE_KEY);
              localStorage.removeItem(CHATBOT_STORAGE_KEY);
            } catch {
              // ignore storage write failures
            }
          }}
          className={`text-[10px] ${textSecondary} hover:text-orange-500`}
        >
          API 키 재설정
        </button>
      </div>

      <div className="flex-1 overflow-y-auto p-3 space-y-3 min-h-0">
        {messages.map((message, index) => (
          <div
            key={index}
            className={`flex gap-2 ${message.role === "user" ? "justify-end" : "justify-start"}`}
          >
            {message.role === "assistant" && (
              <div className="shrink-0">
                <Bot className="size-5 text-orange-500" />
              </div>
            )}
            <div
              className={`max-w-[80%] rounded p-2 text-xs ${
                message.role === "user"
                  ? `${userMsgBg} ${textPrimary}`
                  : `${assistantMsgBg} ${textPrimary}`
              }`}
            >
              <div className="whitespace-pre-wrap">{message.content}</div>
              <div className={`text-[10px] ${textSecondary} mt-1`}>
                {message.timestamp.toLocaleTimeString('ko-KR', { hour: '2-digit', minute: '2-digit' })}
              </div>
            </div>
            {message.role === "user" && (
              <div className="shrink-0">
                <User className={`size-5 ${textSecondary}`} />
              </div>
            )}
          </div>
        ))}
        {isLoading && (
          <div className="flex gap-2 justify-start">
            <div className="shrink-0">
              <Bot className="size-5 text-orange-500" />
            </div>
            <div className={`${assistantMsgBg} rounded p-2`}>
              <Loader2 className="size-4 animate-spin text-orange-500" />
            </div>
          </div>
        )}
        <div ref={messagesEndRef} />
      </div>

      <div className={`p-3 border-t ${borderColor} shrink-0`}>
        <div className="flex gap-2">
          <Input
            placeholder="보안 취약점에 대해 질문하세요..."
            value={input}
            onChange={(e) => setInput(e.target.value)}
            onKeyPress={handleKeyPress}
            disabled={isLoading}
            className={`flex-1 text-xs font-mono ${cardBg} ${textPrimary} border ${borderColor}`}
          />
          <button
            onClick={sendMessage}
            disabled={isLoading || !input.trim()}
            className={`px-3 py-2 rounded border ${borderColor} ${cardBg} ${hoverBg} transition-colors disabled:opacity-50 disabled:cursor-not-allowed`}
          >
            {isLoading ? (
              <Loader2 className="size-4 animate-spin" />
            ) : (
              <Send className="size-4" />
            )}
          </button>
        </div>
      </div>
    </div>
  );
}
