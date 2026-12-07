using System.Text.Json;
using System.Text.Json.Serialization;

namespace Lunalyr.Core.Karaoke.Tunes;

/// <summary>
/// One note: seconds, and a fractional MIDI number. Saved as three whole numbers (milliseconds, milliseconds, cents),
/// about a quarter of the room its fields took by name, which is still read. Ported from Mac 2388a67 and 9caf4d5
/// (KaraokeTune.swift).
/// </summary>
[JsonConverter(typeof(KaraokeTuneNoteConverter))]
public readonly record struct KaraokeTuneNote(double Start, double End, double Midi);

/// <summary>Writes a note as <c>[ms, ms, cents]</c>; reads that or the older <c>{"start","end","midi"}</c>.</summary>
public sealed class KaraokeTuneNoteConverter : JsonConverter<KaraokeTuneNote>
{
    public override KaraokeTuneNote Read(ref Utf8JsonReader reader, Type typeToConvert, JsonSerializerOptions options)
    {
        if (reader.TokenType == JsonTokenType.StartArray)
        {
            var row = new double[3];
            for (var k = 0; k < 3; k++)
            {
                if (!reader.Read() || reader.TokenType != JsonTokenType.Number)
                {
                    throw new JsonException("A note row needs three numbers.");
                }
                row[k] = reader.GetDouble();
            }
            // Anything after the third number is not ours; skip it.
            while (reader.Read() && reader.TokenType != JsonTokenType.EndArray)
            {
                reader.Skip();
            }
            return new KaraokeTuneNote(row[0] / 1000, row[1] / 1000, row[2] / 100);
        }
        if (reader.TokenType != JsonTokenType.StartObject)
        {
            throw new JsonException("A note is a row or an object.");
        }
        double? start = null, end = null, midi = null;
        while (reader.Read() && reader.TokenType != JsonTokenType.EndObject)
        {
            var name = reader.GetString();
            reader.Read();
            switch (name)
            {
                case "start": start = reader.GetDouble(); break;
                case "end": end = reader.GetDouble(); break;
                case "midi": midi = reader.GetDouble(); break;
                default: reader.Skip(); break;
            }
        }
        return start is { } s && end is { } e && midi is { } m ? new KaraokeTuneNote(s, e, m) : throw new JsonException("A note needs start, end and midi.");
    }

    public override void Write(Utf8JsonWriter writer, KaraokeTuneNote value, JsonSerializerOptions options)
    {
        writer.WriteStartArray();
        writer.WriteNumberValue(Whole(value.Start, 1000));
        writer.WriteNumberValue(Whole(value.End, 1000));
        writer.WriteNumberValue(Whole(value.Midi, 100));
        writer.WriteEndArray();
    }

    private static long Whole(double value, double scale)
    {
        var rounded = Math.Round(value * scale, MidpointRounding.AwayFromZero);
        return double.IsFinite(rounded) && Math.Abs(rounded) < 9e18 ? (long)rounded : 0;
    }
}
