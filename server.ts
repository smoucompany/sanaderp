import express from "express";
import path from "path";
import { createServer as createViteServer } from "vite";
import { GoogleGenAI, Type } from "@google/genai";
import dotenv from "dotenv";

dotenv.config();

const app = express();
const PORT = process.env.PORT ? parseInt(process.env.PORT, 10) : 3000;

// Increase file size limit for base64 images from camera capture
app.use(express.json({ limit: "50mb" }));
app.use(express.urlencoded({ limit: "50mb", extended: true }));

// Lazy GoogleGenAI client to prevent crash if key is not defined on startup
let aiClient: GoogleGenAI | null = null;
function getAi() {
  if (!aiClient) {
    const key = process.env.GEMINI_API_KEY;
    if (!key) {
      throw new Error("GEMINI_API_KEY is missing. Please configure it in your Secrets panel.");
    }
    aiClient = new GoogleGenAI({
      apiKey: key,
      httpOptions: {
        headers: {
          'User-Agent': 'aistudio-build',
        }
      }
    });
  }
  return aiClient;
}

// API endpoint for OCR scanning and data autofill
app.post("/api/ocr", async (req, res) => {
  try {
    const { image, docType } = req.body;
    if (!image) {
      return res.status(400).json({ error: "Image base64 data is required" });
    }

    // Process base64 parsing
    let rawBase64 = image;
    let mimeType = "image/jpeg";
    
    if (image.startsWith("data:")) {
      const match = image.match(/^data:([^;]+);base64,(.+)$/);
      if (match) {
        mimeType = match[1];
        rawBase64 = match[2];
      }
    }

    const ai = getAi();
    
    // Choose schema structure according to document type
    let properties: any = {};
    let requiredFields: string[] = [];
    let systemPrompt = "";

    if (docType === "cr") {
      systemPrompt = "You are an expert OCR AI specializing in reading Saudi Commercial Registrations (السجلات التجارية). Extract the required fields from this image. Dates should be returned as ISO dates (YYYY-MM-DD). Convert Hijri dates to Gregorian if clearly possible, or extract the written Gregorian date. If english terms are missing, translate the Arabic fields dynamically.";
      properties = {
        regNumber: { type: Type.STRING, description: "رقم السجل التجاري" },
        companyNameAr: { type: Type.STRING, description: "اسم الشركة بالعربية" },
        companyNameEn: { type: Type.STRING, description: "اسم الشركة بالإنجليزية" },
        activityAr: { type: Type.STRING, description: "النشاط أو الغرض بالعربية" },
        activityEn: { type: Type.STRING, description: "النشاط بالإنجليزية" },
        cityAr: { type: Type.STRING, description: "المدينة أو المركز بالتفصيل" },
        cityEn: { type: Type.STRING, description: "المدينة بالإنجليزية" },
        issueDate: { type: Type.STRING, description: "تاريخ الإصدار الهجري أو الميلادي بصيغة ميلادية YYYY-MM-DD" },
        expiryDate: { type: Type.STRING, description: "تاريخ الانتهاء بصيغة ميلادية YYYY-MM-DD" },
        notesAr: { type: Type.STRING, description: "أي ملاحظات إضافية بالعربية" },
        notesEn: { type: Type.STRING, description: "Additional Notes in English" }
      };
      requiredFields = ["regNumber", "companyNameAr"];
    } else if (docType === "license") {
      systemPrompt = "You are an expert OCR AI specializing in Saudi Municipal Licenses (رخص البلدية / الدفاع المدني). Extract the information precisely. Select appropriate license type: بلدية, دفاع مدني, لوحات, نشاط تجاري, ترخيص خاص.";
      properties = {
        licenseNumber: { type: Type.STRING, description: "رقم الرخصة" },
        licenseTypeAr: { type: Type.STRING, description: "نوع الرخصة: بلدية أو دفاع مدني أو لوحات أو نشاط تجاري أو ترخيص خاص" },
        facilityNameAr: { type: Type.STRING, description: "اسم المنشأة أو المحل بالعربية" },
        facilityNameEn: { type: Type.STRING, description: "اسم المنشأة بالإنجليزية" },
        issueDate: { type: Type.STRING, description: "تاريخ البداية بصيغة YYYY-MM-DD" },
        expiryDate: { type: Type.STRING, description: "تاريخ النهاية بصيغة YYYY-MM-DD" },
        notesAr: { type: Type.STRING, description: "ملاحظات إضافية" },
        notesEn: { type: Type.STRING, description: "Notes in English" }
      };
      requiredFields = ["licenseNumber", "facilityNameAr"];
    } else if (docType === "iqama") {
      systemPrompt = "You are an expert Saudi Muqeem Iqama OCR reader. Scan the employee photos/words on the document, and pull the name, nationalities, profession, iqama ID, dates, and sponsor names.";
      properties = {
        employeeNameAr: { type: Type.STRING, description: "اسم المقيم الكامل باللغة العربية" },
        employeeNameEn: { type: Type.STRING, description: "Employee Full Name in English" },
        iqamaNumber: { type: Type.STRING, description: "رقم الإقامة المكون من 10 خانات" },
        nationalityAr: { type: Type.STRING, description: "الجنسية بالعربية" },
        nationalityEn: { type: Type.STRING, description: "Nationality in English" },
        professionAr: { type: Type.STRING, description: "المهنة المدونة بالعربية" },
        professionEn: { type: Type.STRING, description: "Profession in English" },
        issueDate: { type: Type.STRING, description: "تاريخ الإصدار بصيغة YYYY-MM-DD" },
        expiryDate: { type: Type.STRING, description: "تاريخ الانتهاء بصيغة YYYY-MM-DD" },
        sponsorAr: { type: Type.STRING, description: "صاحب العمل / الكفيل بالعربية" },
        sponsorEn: { type: Type.STRING, description: "Sponsor name in English" }
      };
      requiredFields = ["iqamaNumber", "employeeNameAr"];
    } else {
      // Default / health
      systemPrompt = "You are an OCR reader for Health Certificates (الشهادات الصحية للعاملين). Scan the name, certificate number, work details and dates.";
      properties = {
        employeeNameAr: { type: Type.STRING, description: "اسم العامل بالعربية" },
        employeeNameEn: { type: Type.STRING, description: "Employee Name in English" },
        certificateNumber: { type: Type.STRING, description: "رقم الشهادة الصحية" },
        issueDate: { type: Type.STRING, description: "تاريخ الإصدار YYYY-MM-DD" },
        expiryDate: { type: Type.STRING, description: "تاريخ الانتهاء YYYY-MM-DD" },
        notesAr: { type: Type.STRING, description: "ملاحظات" },
        notesEn: { type: Type.STRING, description: "Notes" }
      };
      requiredFields = ["certificateNumber", "employeeNameAr"];
    }

    const response = await ai.models.generateContent({
      model: "gemini-3.5-flash",
      contents: [
        {
          inlineData: {
            mimeType: mimeType,
            data: rawBase64,
          },
        },
        {
          text: `Scan this document image and return the structured values. Only extract real observable data. If something is completely unreadable, leave it blank.`,
        },
      ],
      config: {
        systemInstruction: systemPrompt,
        responseMimeType: "application/json",
        responseSchema: {
          type: Type.OBJECT,
          properties: properties,
          required: requiredFields
        }
      }
    });

    const ocrResult = JSON.parse(response.text || "{}");
    return res.json({ success: true, data: ocrResult });

  } catch (error: any) {
    console.error("OCR API error in server:", error);
    return res.status(500).json({ error: error.message || "Failed to process OCR scan" });
  }
});

// Setup Vite Dev server or production static serving
async function startServer() {
  if (process.env.NODE_ENV !== "production") {
    const vite = await createViteServer({
      server: { middlewareMode: true },
      appType: "spa",
    });
    app.use(vite.middlewares);
  } else {
    const distPath = path.join(process.cwd(), "dist");
    app.use(express.static(distPath));
    app.get("*", (req, res) => {
      res.sendFile(path.join(distPath, "index.html"));
    });
  }

  app.listen(PORT, "0.0.0.0", () => {
    console.log(`[SanaD Server] Backend running on port ${PORT}`);
  });
}

startServer();
