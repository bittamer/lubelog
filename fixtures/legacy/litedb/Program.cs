// Write or check the LiteDB fixtures and what LubeLogger works out from them. The script
// tools/legacy-fixtures.sh compiles this together with the frozen application's own models and
// calculations, so the files have the types and names it would write and the figures it would show.
//   litedb write|check documents.json directory
using System.Globalization;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.Json.Serialization;
using CarCareTracker.Helper;
using CarCareTracker.Logic;
using CarCareTracker.Models;
using LiteDB;
using JsonSerializer = System.Text.Json.JsonSerializer;

CultureInfo.CurrentCulture = CultureInfo.InvariantCulture;
var write = args[0] == "write";
var sources = JsonNode.Parse(File.ReadAllText(args[1]))!.AsObject();
var failures = 0;
foreach (var (source, tables) in sources)
{
    var path = Path.Combine(args[2], source, "data", "cartracker.db");
    if (write) File.Delete(path);
    // Read a copy, because LiteDB may write to whatever it opens.
    var opened = write ? path : Path.GetTempFileName() + ".db";
    if (!write) File.Copy(path, opened, true);
    using (var db = new LiteDatabase(opened))
    {
        foreach (var (table, documents) in tables!.AsObject())
            failures += Table(db, table, documents!.AsArray());
        db.Checkpoint();
    }
    Console.WriteLine($"{(write ? "wrote" : "checked")} {source}/data/cartracker.db");

    var shown = Path.Combine(args[2], source, "lubelogger.json");
    var figures = Figures(tables!.AsObject());
    if (write) File.WriteAllText(shown, figures);
    else if (File.ReadAllText(shown) != figures)
    {
        Console.Error.WriteLine($"{source}/lubelogger.json differs from what LubeLogger calculates");
        failures++;
    }
    Console.WriteLine($"{(write ? "wrote" : "checked")} {source}/lubelogger.json");
}
return failures == 0 ? 0 : 1;

// What its reports say about each vehicle. Its own code calculates every number here.
string Figures(JsonObject tables)
{
    List<T> Of<T>(string table, int vehicle) => tables[table]!.AsArray()
        .Where(d => (int)d!["VehicleId"]! == vehicle).Select(d => d.Deserialize<T>()!).ToList();
    // Neither calculation reaches the database that these would open.
    var logic = new VehicleLogic(null!, null!, null!, null!, null!, null!, null!, null!, null!, null!,
        null!, null!, null!, null!, null!, null!, null!);
    var gas = new GasHelper();
    var vehicles = new JsonArray();
    foreach (var vehicle in tables["vehicles"]!.AsArray().Select(d => d.Deserialize<Vehicle>()!))
    {
        var records = new VehicleRecords
        {
            ServiceRecords = Of<ServiceRecord>("servicerecords", vehicle.Id),
            CollisionRecords = Of<CollisionRecord>("collisionrecords", vehicle.Id),
            UpgradeRecords = Of<UpgradeRecord>("upgraderecords", vehicle.Id),
            GasRecords = Of<GasRecord>("gasrecords", vehicle.Id),
            TaxRecords = Of<TaxRecord>("taxrecords", vehicle.Id),
            OdometerRecords = Of<OdometerRecord>("odometerrecords", vehicle.Id),
        };
        var fills = gas.GetGasRecordViewModels(records.GasRecords, true, false, vehicle.IsElectric);
        var metric = gas.GetGasRecordViewModels(records.GasRecords, false, false, vehicle.IsElectric);
        var counted = fills.Where(f => f.IncludeInAverage).ToList();
        vehicles.Add(new JsonObject
        {
            ["id"] = vehicle.Id,
            ["total_cost"] = Plain(logic.GetVehicleTotalCost(records)),
            ["highest_reading"] = logic.GetMaxMileage(records),
            ["lowest_reading"] = logic.GetMinMileage(records),
            ["average"] = new JsonObject
            {
                ["records"] = counted.Count,
                ["distance"] = counted.Sum(f => f.DeltaMileage),
                ["quantity"] = Plain(counted.Sum(f => f.Gallons)),
                ["distance_per_unit"] = gas.GetAverageGasMileage(fills, true),
                ["units_per_100"] = gas.GetAverageGasMileage(metric, false),
            },
        });
    }
    var indented = new JsonSerializerOptions { WriteIndented = true };
    return new JsonObject { ["vehicles"] = vehicles }.ToJsonString(indented) + "\n";
}

string Plain(decimal value) => value.ToString("0.############################");

int Table(LiteDatabase db, string table, JsonArray documents) => table switch
{
    "vehicles" => Rows<Vehicle>(db, table, documents),
    "gasrecords" => Rows<GasRecord>(db, table, documents),
    "servicerecords" => Rows<ServiceRecord>(db, table, documents),
    "collisionrecords" => Rows<CollisionRecord>(db, table, documents),
    "upgraderecords" => Rows<UpgradeRecord>(db, table, documents),
    "taxrecords" => Rows<TaxRecord>(db, table, documents),
    "odometerrecords" => Rows<OdometerRecord>(db, table, documents),
    "notes" => Rows<Note>(db, table, documents),
    "reminderrecords" => Rows<ReminderRecord>(db, table, documents),
    "planrecords" => Rows<PlanRecord>(db, table, documents),
    "supplyrecords" => Rows<SupplyRecord>(db, table, documents),
    "equipmentrecords" => Rows<EquipmentRecord>(db, table, documents),
    "inspectionrecords" => Rows<InspectionRecord>(db, table, documents),
    "userrecords" => Rows<UserData>(db, table, documents),
    "userconfigrecords" => Rows<UserConfigData>(db, table, documents),
    "useraccessrecords" => Rows<UserAccess>(db, table, documents),
    "userhouseholdrecords" => Rows<UserHousehold>(db, table, documents),
    "extrafields" => Rows<RecordExtraField>(db, table, documents),
    "tokenrecords" => Rows<Token>(db, table, documents),
    "apikeyrecords" => Rows<APIKey>(db, table, documents),
    _ => throw new InvalidOperationException($"No legacy model for {table}"),
};

int Rows<T>(LiteDatabase db, string table, JsonArray documents)
{
    var collection = db.GetCollection<T>(table);
    if (write && documents.Count > 0)
        collection.Insert(documents.Select(d => d.Deserialize<T>()!));
    // Reading back through the model proves that the JSON names every property correctly.
    var options = new JsonSerializerOptions { Converters = { new PlainDate() } };
    var stored = collection.FindAll().Select(r => NullToEmpty(JsonSerializer.SerializeToNode(r, options))).ToList();
    var wrong = stored.Count == documents.Count ? 0 : 1;
    for (var i = 0; wrong == 0 && i < stored.Count; i++)
        if (!JsonNode.DeepEquals(stored[i], documents[i]))
        {
            Console.Error.WriteLine($"{table}: expected {documents[i]!.ToJsonString()}\n  stored {stored[i]!.ToJsonString()}");
            wrong = 1;
        }
    if (wrong > 0) Console.Error.WriteLine($"{table} differs from generate.py");
    return wrong;
}

// LiteDB turns empty strings into null on the way in, in the legacy application too.
JsonNode? NullToEmpty(JsonNode? node)
{
    if (node is JsonObject record)
        foreach (var name in record.Select(p => p.Key).ToList())
            if (record[name] is null) record[name] = ""; else NullToEmpty(record[name]);
    else if (node is JsonArray items)
        foreach (var item in items) NullToEmpty(item);
    return node;
}

class PlainDate : JsonConverter<DateTime>
{
    public override DateTime Read(ref Utf8JsonReader reader, Type type, JsonSerializerOptions options) =>
        reader.GetDateTime();
    public override void Write(Utf8JsonWriter writer, DateTime value, JsonSerializerOptions options) =>
        writer.WriteStringValue(value.ToString("yyyy-MM-ddTHH:mm:ss"));
}
