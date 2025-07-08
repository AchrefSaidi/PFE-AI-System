import {
  S3Client,
  PutObjectCommand,
  ObjectCannedACL,
  HeadBucketCommand,
  CreateBucketCommand,
  GetObjectCommand,
} from "@aws-sdk/client-s3";
import { getSignedUrl } from "@aws-sdk/s3-request-presigner";
import { NextResponse } from "next/server";
import { Readable } from "stream";
import * as xlsx from "xlsx";

function createS3Client() {
  if (process.env.USE_MINIO === "true") {
    console.log("Creating MinIO client");
    return new S3Client({
      region: "us-east-1",
      endpoint: "http://localhost:9000",
      credentials: {
        accessKeyId: "minioadmin",
        secretAccessKey: "minioadmin",
      },
      forcePathStyle: true,
    });
  } else {
    console.log("Creating AWS S3 client");
    return new S3Client({
      region: process.env.AWS_REGION!,
    });
  }
}

const s3 = createS3Client();

async function ensureBucketExists(bucketName: string) {
  try {
    await s3.send(new HeadBucketCommand({ Bucket: bucketName }));
  } catch (err: any) {
    if (err.name === "NotFound" && process.env.USE_MINIO === "true") {
      try {
        await s3.send(new CreateBucketCommand({ Bucket: bucketName }));
        console.log(`Created MinIO bucket: ${bucketName}`);
      } catch (createErr: any) {
        console.error(`❌ Failed to create bucket: ${createErr.message}`);
      }
    }
  }
}

async function streamToBuffer(readableStream: Readable): Promise<Buffer> {
  const chunks: Buffer[] = [];
  for await (const chunk of readableStream) {
    chunks.push(Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk));
  }
  return Buffer.concat(chunks);
}

async function convertXLSXtoCSV(
  bucket: string,
  key: string,
  metadata: Record<string, string>
) {
  try {
    const obj = await s3.send(
      new GetObjectCommand({ Bucket: bucket, Key: key })
    );
    const body = await streamToBuffer(obj.Body as Readable);
    const workbook = xlsx.read(body, { type: "buffer" });

    const csvFiles: { name: string; content: string }[] = [];

    workbook.SheetNames.forEach((sheetName) => {
      const sheet = workbook.Sheets[sheetName];
      const csv = xlsx.utils.sheet_to_csv(sheet);
      csvFiles.push({ name: sheetName, content: csv });
    });

    const sourceExcelFile = key.split("/").pop();

    for (const { name, content } of csvFiles) {
      let csvKey: string;
      if (name.includes("SDF") || name.includes("FED")) {
        csvKey = key
          .replace(/\.xlsx$/, `__${name}.csv`)
          .replace("documents/general-data-source/", "documents/csv-sdf/");
      } else {
        csvKey = key.replace(/\.xlsx$/, `__${name}.csv`);
      }

      const metadataKey = `${csvKey}.metadata.json`;

      const extendedMetadata = {
        ...metadata,
        source_excel_file: sourceExcelFile!,
      };

      await s3.send(
        new PutObjectCommand({
          Bucket: bucket,
          Key: csvKey,
          Body: content,
          ContentType: "text/csv",
          ACL: ObjectCannedACL.private,
          Metadata: extendedMetadata,
        })
      );

      const metadataBody = JSON.stringify(
        {
          metadataAttributes: {
            ...extendedMetadata,
            originalFileName: csvKey.split("/").pop(),
            uploadedAt: new Date().toISOString(),
          },
        },
        null,
        2
      );

      await s3.send(
        new PutObjectCommand({
          Bucket: bucket,
          Key: metadataKey,
          Body: metadataBody,
          ContentType: "application/json",
          ACL: ObjectCannedACL.private,
        })
      );
    }
  } catch (error) {
    console.error("XLSX conversion failed:", error);
    throw error;
  }
}

export async function GET(req: Request) {
  try {
    const { searchParams } = new URL(req.url);
    const bucketName = process.env.AWS_S3_BUCKET!;
    const files = searchParams.getAll("files");

    if (!files.length) {
      return NextResponse.json({ error: "No files provided" }, { status: 400 });
    }

    const metadata: Record<string, string> = {};
    for (const key of [
      "agent_type",
      "region",
      "crop_type",
      "document_type",
      "topic",
      "certification",
      "language",
    ]) {
      const v = searchParams.get(key);
      if (v) metadata[key] = v;
    }

    await ensureBucketExists(bucketName);

    const signedUrls = await Promise.all(
      files.map(async (file) => {
        const [fileName, fileType] = file.split(":");
        if (!fileName || !fileType) return null;

        const basePath = `documents/general-data-source/${metadata.agent_type}/${metadata.region}/${metadata.crop_type}`;
        const fileKey = `${basePath}/${fileName}`;
        const metadataKey = `${fileKey}.metadata.json`;

        const fileCmd = new PutObjectCommand({
          Bucket: bucketName,
          Key: fileKey,
          ContentType: fileType,
          ACL: ObjectCannedACL.private,
          Metadata: metadata,
        });

        const metaCmd = new PutObjectCommand({
          Bucket: bucketName,
          Key: metadataKey,
          ContentType: "application/json",
          ACL: ObjectCannedACL.private,
        });

        const [signedUrl, metadataUrl] = await Promise.all([
          getSignedUrl(s3, fileCmd, { expiresIn: 600 }),
          getSignedUrl(s3, metaCmd, { expiresIn: 600 }),
        ]);

        if (fileName.endsWith(".xlsx")) {
          setTimeout(
            () => convertXLSXtoCSV(bucketName, fileKey, metadata),
            2000
          );
        }

        return {
          fileName,
          fileKey,
          signedUrl,
          metadataUrl,
        };
      })
    );

    return NextResponse.json({ signedUrls: signedUrls.filter(Boolean) });
  } catch (error) {
    console.error("Error generating signed URLs:", error);
    return NextResponse.json(
      { error: "Internal server error" },
      { status: 500 }
    );
  }
}
