import {
  S3Client,
  PutObjectCommand,
  ObjectCannedACL,
  CreateBucketCommand,
  HeadBucketCommand,
} from "@aws-sdk/client-s3";
import { getSignedUrl } from "@aws-sdk/s3-request-presigner";
import { NextResponse } from "next/server";

const s3 = new S3Client({
  endpoint: "http://localhost:9000",
  region: process.env.AWS_REGION!,
  forcePathStyle: true,
  credentials: {
    accessKeyId: process.env.AWS_ACCESS_KEY_ID!,
    secretAccessKey: process.env.AWS_SECRET_ACCESS_KEY!,
  },
});

async function ensureBucketExists(bucketName: string) {
  try {
    await s3.send(new HeadBucketCommand({ Bucket: bucketName }));
  } catch (err: any) {
    if (err.name === "NotFound") {
      await s3.send(new CreateBucketCommand({ Bucket: bucketName }));
    } else {
      throw err;
    }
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

    const metadata: Record<string,string> = {};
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

        const basePath = `knowledge-base/${metadata.agent_type}/${metadata.region}/${metadata.crop_type}`;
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
